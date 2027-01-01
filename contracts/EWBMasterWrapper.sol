// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IEWBMasterPool {
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf) external;
    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf) external returns (uint256);
    function getUserAccountData(address user)
        external
        view
        returns (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, uint256 ltv, uint256 hf);
    function getConfiguration(address asset) external view returns (uint256);
}
interface IEWBMasterErc20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
}
interface IEWBMasterOracle {
    function getFloorPriceETH() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
    function manualFloorSetAt() external view returns (uint256);
    function manualFloorMaxAge() external view returns (uint256);
    function useManualFloor() external view returns (bool);
}
interface IEWBMasterVault {
    function getLock(uint256 lockId)
        external
        view
        returns (uint256[] memory tokenIds, uint256 faceETH, uint256 faceUSD, uint256 lockedAt, uint256 expiresAt, bool active, string memory purpose);
}
interface IEWBMasterNft {
    function ownerOf(uint256 tokenId) external view returns (address);
}
interface IEWBMasterDeedAccount {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
    function owner() external view returns (address);
}

/// @title EWBMasterWrapper
/// @notice Non-proxy, no delegatecall. Ballet is the only drawdown authority and
///         the only settlement beneficiary. The wrapper verifies the bound
///         ERC-6551 deed account, the WhaleVault V2 lock 2 (#636/#640, 630 ETH),
///         and a Merkle root over the secured rights. USDC and WETH may be
///         borrowed from Aave V3 on the wrapper's own account (HF >= 1.5 before
///         and after), repaid partially or fully, and the deed can only be
///         released by Ballet when no debt stands and no liquidation is active.
///         A creditor can mark default and liquidate the deed while debt stands.
contract EWBMasterWrapper {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant CIRCLE_USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint256 public constant RIGHTS = 9309;
    uint256 public constant LOCK_ID = 2;
    uint256 public constant RIGHT_A = 636;
    uint256 public constant RIGHT_B = 640;
    uint256 public constant FACE = 630 ether;
    uint256 public constant MIN_HF = 1.5e18;
    uint256 public constant MAX_USDC_DRAW = 10_000e6;

    address public immutable pool;
    address public immutable usdc;
    address public immutable usdcDebt;
    address public immutable weth;
    address public immutable wethDebt;
    address public immutable oracle;
    address public immutable whale;
    address public immutable nft;
    address public immutable deedAccount;
    address public immutable creditor;

    bytes32 public deedHash;
    bytes32 public rightsRoot;
    bool public deedAccepted;
    bool public defaulted;
    bool public liquidated;
    bool public released;
    uint256 public totalBorrowedUsdc;
    uint256 public totalBorrowedWeth;
    bool private entered;

    event DeedAccepted(address indexed creditor, bytes32 indexed deedHash, bytes32 rightsRoot);
    event Borrowed(address indexed asset, uint256 amount, uint256 hfBefore, uint256 hfAfter);
    event Repaid(address indexed asset, uint256 amount);
    event DefaultMarked(address indexed by);
    event Liquidated(address indexed by);
    event DeedReleased(address indexed by);

    error Unauthorized();
    error Configuration();
    error InvalidState();
    error InvalidSecurity();
    error InvalidProof();
    error OracleUnavailable();
    error InsufficientCapacity();
    error HealthFactorTooLow();
    error Settlement();
    error Reentrant();

    constructor(
        address pool_,
        address usdc_,
        address usdcDebt_,
        address weth_,
        address wethDebt_,
        address oracle_,
        address whale_,
        address nft_,
        address deedAccount_,
        address creditor_
    ) {
        if (
            pool_ == address(0) || usdc_ == address(0) || usdcDebt_ == address(0) || weth_ == address(0)
                || wethDebt_ == address(0) || oracle_ == address(0) || whale_ == address(0) || nft_ == address(0)
                || deedAccount_ == address(0) || creditor_ == address(0) || creditor_ == BALLET
        ) revert Configuration();
        pool = pool_;
        usdc = usdc_;
        usdcDebt = usdcDebt_;
        weth = weth_;
        wethDebt = wethDebt_;
        oracle = oracle_;
        whale = whale_;
        nft = nft_;
        deedAccount = deedAccount_;
        creditor = creditor_;
    }

    /// @notice The creditor accepts the deed and its rights root on chain.
    function acceptDeed(bytes32 deedHash_, bytes32 rightsRoot_) external {
        if (msg.sender != creditor) revert Unauthorized();
        if (deedHash_ == bytes32(0) || rightsRoot_ == bytes32(0) || deedAccepted) revert InvalidState();
        _security();
        deedHash = deedHash_;
        rightsRoot = rightsRoot_;
        deedAccepted = true;
        emit DeedAccepted(creditor, deedHash_, rightsRoot_);
    }

    /// @notice Merkle proof that a token ID is inside the secured rights root.
    function verifyRight(uint256 tokenId, bytes32[] calldata proof) public view returns (bool) {
        bytes32 node = keccak256(abi.encodePacked(tokenId));
        for (uint256 i = 0; i < proof.length; i++) {
            bytes32 p = proof[i];
            node = node <= p ? keccak256(abi.encodePacked(node, p)) : keccak256(abi.encodePacked(p, node));
        }
        return rightsRoot != bytes32(0) && node == rightsRoot;
    }

    /// @notice Ballet draws USDC on the wrapper's own Aave account (capped at 10,000 USDC).
    function borrowUsdc(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered || !deedAccepted || liquidated || amount == 0 || amount > MAX_USDC_DRAW) revert InvalidState();
        _security();
        _oracle();
        uint256 drawBase = amount * 100;
        _capacity(drawBase, usdc);
        entered = true;
        _borrow(usdc, amount);
        totalBorrowedUsdc += amount;
        entered = false;
    }

    /// @notice Ballet draws WETH on the wrapper's own Aave account, forwarded to Ballet.
    function borrowWeth(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered || !deedAccepted || liquidated || amount == 0) revert InvalidState();
        _security();
        _oracle();
        uint256 ethUsd = IEWBMasterOracle(oracle).getETHUSDPrice();
        uint256 drawBase = (amount * ethUsd) / 1e28;
        _capacity(drawBase, weth);
        entered = true;
        _borrow(weth, amount);
        totalBorrowedWeth += amount;
        entered = false;
    }

    /// @notice Partial or full USDC repayment by Ballet.
    function repay(uint256 amount) external {
        if (msg.sender != BALLET || amount == 0) revert InvalidState();
        _repay(usdc, usdcDebt, amount);
    }

    /// @notice Partial or full WETH repayment by Ballet.
    function repayWeth(uint256 amount) external {
        if (msg.sender != BALLET || amount == 0) revert InvalidState();
        _repay(weth, wethDebt, amount);
    }

    /// @notice The creditor marks the loan in default while debt stands.
    function markDefault() external {
        if (msg.sender != creditor) revert Unauthorized();
        if (defaulted || outstanding18() == 0) revert InvalidState();
        defaulted = true;
        emit DefaultMarked(msg.sender);
    }

    /// @notice The creditor liquidates the deed security while defaulted debt stands.
    function liquidateDeed() external {
        if (msg.sender != creditor) revert Unauthorized();
        if (!defaulted || liquidated || released || outstanding18() == 0) revert InvalidState();
        liquidated = true;
        emit Liquidated(msg.sender);
    }

    /// @notice Debt-controlled release: Ballet may release the deed only with no
    ///         debt outstanding and no liquidation in force.
    function releaseDeed() external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (!releaseAllowed()) revert InvalidState();
        released = true;
        emit DeedReleased(msg.sender);
    }

    function releaseAllowed() public view returns (bool) {
        (uint256 u, uint256 w) = outstanding();
        return deedAccepted && !liquidated && !released && u == 0 && w == 0;
    }

    function outstanding() public view returns (uint256 usdcOwed, uint256 wethOwed) {
        usdcOwed = IEWBMasterErc20(usdcDebt).balanceOf(address(this));
        wethOwed = IEWBMasterErc20(wethDebt).balanceOf(address(this));
    }

    function outstanding18() public view returns (uint256) {
        (uint256 u, uint256 w) = outstanding();
        return u * 1e12 + w;
    }

    function readiness()
        external
        view
        returns (bool ready, uint256 hf, uint256 floorETH, uint256 ethUsd, uint256 owed, bytes32 deed)
    {
        (uint256 collateral, , uint256 available, , , uint256 hfNow) = IEWBMasterPool(pool).getUserAccountData(address(this));
        hf = hfNow;
        floorETH = IEWBMasterOracle(oracle).getFloorPriceETH();
        ethUsd = IEWBMasterOracle(oracle).getETHUSDPrice();
        owed = outstanding18();
        deed = deedHash;
        ready = deedAccepted && rightsRoot != bytes32(0) && collateral != 0 && available != 0 && hf >= MIN_HF
            && floorETH > 0 && ethUsd > 0;
    }

    // ── internals ──

    function _borrow(address asset, uint256 amount) private {
        uint256 beforeBallet = IEWBMasterErc20(asset).balanceOf(BALLET);
        (, , , , , uint256 hfBefore) = IEWBMasterPool(pool).getUserAccountData(address(this));
        IEWBMasterPool(pool).borrow(asset, amount, 2, 0, address(this));
        if (IEWBMasterErc20(asset).balanceOf(address(this)) < amount) revert Settlement();
        (, , , , , uint256 hfAfter) = IEWBMasterPool(pool).getUserAccountData(address(this));
        if (hfAfter < MIN_HF) revert HealthFactorTooLow();
        if (!IEWBMasterErc20(asset).transfer(BALLET, amount) || IEWBMasterErc20(asset).balanceOf(BALLET) != beforeBallet + amount) {
            revert Settlement();
        }
        emit Borrowed(asset, amount, hfBefore, hfAfter);
    }

    function _repay(address asset, address debtToken, uint256 amount) private {
        uint256 owed = IEWBMasterErc20(debtToken).balanceOf(address(this));
        if (owed == 0) revert InvalidState();
        uint256 pay = amount > owed ? owed : amount;
        if (!IEWBMasterErc20(asset).transferFrom(BALLET, address(this), pay)) revert Settlement();
        IEWBMasterErc20(asset).approve(pool, pay);
        IEWBMasterPool(pool).repay(asset, pay, 2, address(this));
        emit Repaid(asset, pay);
    }

    function _capacity(uint256 drawBase, address asset) private view {
        (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, , uint256 hfBefore) =
            IEWBMasterPool(pool).getUserAccountData(address(this));
        if (hfBefore < MIN_HF) revert HealthFactorTooLow();
        if (collateral == 0 || threshold == 0 || threshold > 10_000) revert InsufficientCapacity();
        if (available < drawBase) revert InsufficientCapacity();
        if (collateral * threshold < (debt + drawBase) * 15_000) revert InsufficientCapacity();
        uint256 cfg = IEWBMasterPool(pool).getConfiguration(asset);
        if (((cfg >> 56) & 1) == 0) revert InsufficientCapacity();
        if (((cfg >> 57) & 1) == 1) revert InsufficientCapacity();
        if (((cfg >> 58) & 1) == 0) revert InsufficientCapacity();
        if (((cfg >> 60) & 1) == 1) revert InsufficientCapacity();
    }

    function _security() private view {
        (uint256[] memory ids, uint256 face, , , , bool active, ) = IEWBMasterVault(whale).getLock(LOCK_ID);
        if (!active || face != FACE || ids.length != 2) revert InvalidSecurity();
        if (!((ids[0] == RIGHT_A && ids[1] == RIGHT_B) || (ids[0] == RIGHT_B && ids[1] == RIGHT_A))) revert InvalidSecurity();
        if (IEWBMasterNft(nft).ownerOf(RIGHT_A) != BALLET || IEWBMasterNft(nft).ownerOf(RIGHT_B) != BALLET) revert InvalidSecurity();
        (uint256 chainId, address tokenContract, uint256 tokenId) = IEWBMasterDeedAccount(deedAccount).token();
        if (chainId != block.chainid || tokenContract != nft || tokenId != RIGHT_A) revert InvalidSecurity();
        if (IEWBMasterDeedAccount(deedAccount).owner() != BALLET) revert InvalidSecurity();
    }

    function _oracle() private view {
        if (IEWBMasterOracle(oracle).useManualFloor()) {
            uint256 setAt = IEWBMasterOracle(oracle).manualFloorSetAt();
            uint256 maxAge = IEWBMasterOracle(oracle).manualFloorMaxAge();
            if (setAt == 0 || maxAge == 0 || block.timestamp < setAt || block.timestamp - setAt > maxAge) {
                revert OracleUnavailable();
            }
        }
        if (IEWBMasterOracle(oracle).getETHUSDPrice() == 0 || IEWBMasterOracle(oracle).getFloorPriceETH() == 0) {
            revert OracleUnavailable();
        }
    }
}
