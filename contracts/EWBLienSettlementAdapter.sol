// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IAdapterDexToken {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

interface IAdapterPool {
    function borrow(address asset, uint256 amount, uint256 mode, uint16 referral, address onBehalfOf) external;
    function repay(address asset, uint256 amount, uint256 mode, address onBehalfOf) external returns (uint256);
    function getUserAccountData(address user)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

interface IAdapterDebt {
    function balanceOf(address account) external view returns (uint256);
    function borrowAllowance(address from, address to) external view returns (uint256);
}

interface IAdapterRouter {
    struct ExactInputSingleParams {
        address tokenIn;
        address tokenOut;
        uint24 fee;
        address recipient;
        uint256 deadline;
        uint256 amountIn;
        uint256 amountOutMinimum;
        uint160 sqrtPriceLimitX96;
    }
    function exactInputSingle(ExactInputSingleParams calldata p) external payable returns (uint256);
}

/// @notice Single-contract least-change adapter for the existing deployed EWB
///         infrastructure: records the #761/#871 deed lock (630 ETH face,
///         730-day minimum), enforces the shared 20 WETH cap and HF >= 2.0,
///         borrows WETH on Aave through the provider's existing delegation,
///         swaps on a fixed Uniswap V3 WETH/USDC route and settles USDC only
///         to Ballet. Release is blocked while WETH debt stands or before
///         expiry. Uses existing deployed collection/oracle/Aave/registry-free.
contract EWBLienSettlementAdapter {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant WETH_DEBT = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    address public constant SWAP_ROUTER = 0xE592427A0AEce92De3Edee1F18E0157C05861564;
    uint24 public constant SWAP_FEE = 500;
    uint256 public constant DEED_FACE_ETH = 630 ether;
    uint256 public constant RIGHT_FACE_ETH = 315 ether;
    uint256 public constant TERM = 730 days;
    uint256 public constant CAP_WETH = 20 ether;
    uint256 public constant MIN_HF = 2e18;

    address public immutable owner;
    address public immutable provider;
    bytes32 public deedId;
    bool public locked;
    uint256 public lockedAt;
    uint256 public expiresAt;
    uint256 public drawnWeth;

    event DeedBound(bytes32 indexed deedId, uint256 expiresAt);
    event UsdcDrawn(address indexed provider, uint256 amountWeth, uint256 usdcOut, uint256 debtWeth);
    event Repaid(address indexed provider, uint256 wethRepaid, uint256 debtLeft);
    event Released(uint256 timestamp);

    error NotOwner();
    error InvalidState();
    error WrongRights();
    error RightMinted(uint256 tokenId);
    error UnknownOwnerFailure(uint256 tokenId);
    error ZeroAmount();
    error Expired();
    error CapExceeded(uint256 requested, uint256 cap);
    error NoCollateral();
    error HealthFactorTooLow(uint256 hf);
    error DelegationMissing(uint256 allowance, uint256 required);
    error DeadlineExpired();
    error SwapOutputTooLow(uint256 received, uint256 minimum);
    error TransferFailed();
    error DebtOutstanding(uint256 debt);
    error NotMatured(uint256 expiry);

    constructor(address provider_) {
        if (provider_ == address(0)) revert InvalidState();
        owner = BALLET;
        provider = provider_;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    function _unminted(uint256 id) private view returns (bool) {
        (bool ok, bytes memory reason) = NFT.staticcall(abi.encodeWithSelector(0x6352211e, id));
        return !ok
            && keccak256(reason)
                == keccak256(abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token"));
    }

    function _requireUnminted(uint256 id) private view {
        (bool ok, bytes memory reason) = NFT.staticcall(abi.encodeWithSelector(0x6352211e, id));
        if (ok) revert RightMinted(id);
        if (
            keccak256(reason)
                != keccak256(abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token"))
        ) revert UnknownOwnerFailure(id);
    }

    /// @notice Read-only status of the two underlying rights. These are status
    ///         checks, not an on-chain power over the collection's mint.
    function rightsUnminted() public view returns (bool rights761Unminted, bool rights871Unminted) {
        return (_unminted(761), _unminted(871));
    }

    /// @notice Deed enforcement view: locked, unexpired for minExpiry, and both
    ///         #761/#871 still unminted.
    function enforced(uint256 minExpiry) external view returns (bool) {
        return locked && block.timestamp < expiresAt && expiresAt >= minExpiry && _unminted(761) && _unminted(871);
    }

    /// @notice Bind the deed over unminted rights #761 and #871 for 730+ days.
    function bindDeed(bytes32 id, uint256 expiry) external onlyOwner {
        if (locked || id == bytes32(0)) revert InvalidState();
        if (expiry < block.timestamp + TERM) revert InvalidState();
        _requireUnminted(761);
        _requireUnminted(871);
        deedId = id;
        locked = true;
        lockedAt = block.timestamp;
        expiresAt = expiry;
        emit DeedBound(id, expiry);
    }

    function _validateDraw(uint256 amountWad) private view {
        if (!locked || block.timestamp >= expiresAt) revert Expired();
        _requireUnminted(761);
        _requireUnminted(871);
        if (amountWad == 0) revert ZeroAmount();
        if (drawnWeth + amountWad > CAP_WETH) revert CapExceeded(drawnWeth + amountWad, CAP_WETH);
        uint256 allowance_ = IAdapterDebt(WETH_DEBT).borrowAllowance(provider, address(this));
        if (allowance_ < amountWad) revert DelegationMissing(allowance_, amountWad);
        (uint256 collateral,,,,, uint256 hf) = IAdapterPool(POOL).getUserAccountData(provider);
        if (collateral == 0) revert NoCollateral();
        if (hf < MIN_HF) revert HealthFactorTooLow(hf);
    }

    /// @notice Borrow WETH on Aave, swap on the fixed WETH/USDC route and send
    ///         the USDC only to Ballet. One atomic transaction; failure reverts.
    function drawUSDC(uint256 amountWad, uint256 minUsdcOut, uint256 deadline) external onlyOwner {
        if (block.timestamp > deadline) revert DeadlineExpired();
        _validateDraw(amountWad);
        IAdapterPool(POOL).borrow(WETH, amountWad, 2, 0, provider);
        (,,,,, uint256 hfAfter) = IAdapterPool(POOL).getUserAccountData(provider);
        if (hfAfter < MIN_HF) revert HealthFactorTooLow(hfAfter);
        if (!IAdapterDexToken(WETH).approve(SWAP_ROUTER, amountWad)) revert TransferFailed();
        uint256 usdcBefore = IAdapterDexToken(USDC).balanceOf(address(this));
        IAdapterRouter(SWAP_ROUTER)
            .exactInputSingle(
                IAdapterRouter.ExactInputSingleParams({
                    tokenIn: WETH,
                    tokenOut: USDC,
                    fee: SWAP_FEE,
                    recipient: address(this),
                    deadline: deadline,
                    amountIn: amountWad,
                    amountOutMinimum: minUsdcOut,
                    sqrtPriceLimitX96: 0
                })
            );
        uint256 usdcOut = IAdapterDexToken(USDC).balanceOf(address(this)) - usdcBefore;
        if (usdcOut < minUsdcOut) revert SwapOutputTooLow(usdcOut, minUsdcOut);
        uint256 balletBefore = IAdapterDexToken(USDC).balanceOf(BALLET);
        if (!IAdapterDexToken(USDC).transfer(BALLET, usdcOut)) revert TransferFailed();
        if (IAdapterDexToken(USDC).balanceOf(BALLET) - balletBefore != usdcOut) revert TransferFailed();
        drawnWeth += amountWad;
        emit UsdcDrawn(provider, amountWad, usdcOut, debtWeth());
    }

    /// @notice Repay provider WETH debt with WETH already sent to this adapter.
    function repayWETH(uint256 amountWad) external onlyOwner {
        if (amountWad == 0) revert ZeroAmount();
        uint256 debt = IAdapterDebt(WETH_DEBT).balanceOf(provider);
        if (debt == 0) revert InvalidState();
        if (amountWad > debt) amountWad = debt;
        if (IAdapterDexToken(WETH).balanceOf(address(this)) < amountWad) revert TransferFailed();
        if (!IAdapterDexToken(WETH).approve(POOL, amountWad)) revert TransferFailed();
        IAdapterPool(POOL).repay(WETH, amountWad, 2, provider);
        emit Repaid(provider, amountWad, IAdapterDebt(WETH_DEBT).balanceOf(provider));
    }

    /// @notice Release the deed only after expiry and once WETH debt is zero.
    ///         Release remains allowed if a right was minted during the term:
    ///         a third-party mint cannot lock Ballet out of its own release, and
    ///         draws are already blocked by the unminted check. Status only: the
    ///         adapter cannot stop the collection's public mint.
    function release() external onlyOwner {
        if (!locked) revert InvalidState();
        if (block.timestamp < expiresAt) revert NotMatured(expiresAt);
        uint256 debt = debtWeth();
        if (debt != 0) revert DebtOutstanding(debt);
        locked = false;
        emit Released(block.timestamp);
    }

    function debtWeth() public view returns (uint256) {
        return IAdapterDebt(WETH_DEBT).balanceOf(provider);
    }

    function remainingCap() external view returns (uint256) {
        return drawnWeth >= CAP_WETH ? 0 : CAP_WETH - drawnWeth;
    }
}
