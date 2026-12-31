// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBAaveDrawdownBridge
/// @notice Deed-backed Aave WETH borrowing facility with settlement directly to
///         Ballet. The configured collateral provider is the Aave debtor
///         (`onBehalfOf`) and has delegated WETH borrowing to this contract;
///         this contract borrows WETH against that delegation and settles the
///         WETH (or the unwrapped ETH) to Ballet in one atomic transaction.
///
/// @dev Source only: not deployed and nothing signed here. Proposed terms:
///      stated 630 ETH combined face for #761 and #871,
///      proposed drawdown 20 WETH, term 730
///      days, target health factor >= 2.0, settlement Ballet. The deed's
///      valuation is a recorded term, never collateral Aave accepts; Aave
///      lends only against the provider's deposited collateral and its own
///      WETH credit delegation. WETH needs its own delegation on the Aave
///      WETH variable debt token 0xea51...EFFe; the USDC delegation does not
///      authorise WETH borrowing.
interface IDrawdownBridgePool {
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf)
        external;

    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf)
        external
        returns (uint256);

    function getUserAccountData(address user)
        external
        view
        returns (
            uint256 totalCollateralBase,
            uint256 totalDebtBase,
            uint256 availableBorrowsBase,
            uint256 currentLiquidationThreshold,
            uint256 ltv,
            uint256 healthFactor
        );
}

interface IDrawdownBridgeToken {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

interface IDrawdownBridgeWeth is IDrawdownBridgeToken {
    function withdraw(uint256 amount) external;
}

interface IDrawdownBridgeDebt {
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}

interface IDrawdownBridgeOracle {
    function getAssetPrice(address asset) external view returns (uint256);
}

interface ISwapRouterV3 {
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

    function exactInputSingle(ExactInputSingleParams calldata params) external payable returns (uint256 amountOut);
}

interface IDrawdownBridgeNft {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IDrawdownBridgeRegistry {
    function account(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        external
        view
        returns (address);
}

interface IDrawdownBridgeAuthority {
    function enforced(uint256 minExpiry) external view returns (bool);
    function recorder() external view returns (address);
    function implementation() external view returns (address);
    function recordDraw(uint256 amountWeth, uint256 beforeDebt) external;
    function recordRepay(uint256 amountWeth, uint256 beforeDebt) external;
    function rightStatus(uint256 tokenId) external view returns (address account, bool bound);
    function lockState()
        external
        view
        returns (
            uint256 whaleLockId,
            uint256 expiry,
            uint256 statedValueEth,
            uint256 oracleFloor,
            uint256 debt,
            uint256 drawn,
            bytes32 deed
        );
}

contract EWBAaveDrawdownBridge {
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address public constant WETH_DEBT = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    address public constant AWETH = 0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8;
    address public constant AAVE_ORACLE = 0x54586bE62E3c3580375aE3723C145253060Ca0C2;
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant EWB_NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    // Restricted swap routing: one fixed Uniswap V3 SwapRouter and one fixed
    // WETH/USDC pool fee. No caller-supplied router, token, fee or route.
    address public constant SWAP_ROUTER = 0xE592427A0AEce92De3Edee1F18E0157C05861564;
    uint24 public constant SWAP_FEE = 500;
    bytes32 private constant ZERO_SALT = bytes32(0);

    uint256 public constant RIGHT_A = 761;
    uint256 public constant RIGHT_B = 871;
    uint256 public constant DEED_VALUE_ETH = 630 ether;
    uint256 public constant MIN_HEALTH_FACTOR = 2e18;
    uint256 public constant INITIAL_DRAW_LIMIT_WETH = 20 ether;
    /// @notice Default lifetime cap. Ballet may raise it before any draw
    ///         (setLifetimeCap), never above the deed's 630 ETH face value.
    uint256 public constant LIFETIME_CAP_WETH = 20 ether;
    uint256 public constant TERM = 730 days;

    address public immutable owner;
    address public immutable provider;
    address public immutable implementation;
    address public immutable authority;
    uint256 public immutable expiresAt;

    uint256 public drawLimit = INITIAL_DRAW_LIMIT_WETH;
    uint256 public lifetimeCapWeth = LIFETIME_CAP_WETH;
    uint256 public drawnWeth;

    uint256 private _status = 1;

    event WethDrawn(
        address indexed provider,
        uint256 amountWeth,
        uint256 totalDrawn,
        uint256 healthFactorBefore,
        uint256 healthFactorAfter
    );
    event EthSettled(address indexed to, uint256 amountEth);
    event UsdcSettled(address indexed to, uint256 amountWethIn, uint256 usdcOut, uint256 minUsdcOut, uint256 deadline);
    event Repaid(address indexed provider, uint256 amountWeth, uint256 wethRepaid);
    event DrawLimitSet(uint256 previousLimit, uint256 newLimit);
    event LifetimeCapSet(uint256 previousCap, uint256 newCap);

    error NotOwner();
    error WrongRoute();
    error ZeroAddress();
    error ZeroAmount();
    error Expired();
    error NoCollateral();
    error DelegationMissing(address provider, uint256 allowance, uint256 required);
    error HealthFactorTooLow(uint256 healthFactor);
    error DrawLimitExceeded(uint256 requestedTotal, uint256 limit);
    error LimitAboveCeiling(uint256 newLimit, uint256 ceiling);
    error DrawAlreadyRecorded(uint256 drawn);
    error BorrowDeltaMismatch(uint256 received, uint256 expected);
    error SettlementDeltaMismatch(uint256 received, uint256 expected);
    error NothingOwed();
    error InsufficientWeth(uint256 balance, uint256 required);
    error ApproveFailed();
    error TransferFailed();
    error EthTransferFailed();
    error Reentrant();
    error DeadlineExpired();
    error SwapApproveFailed();
    error SwapFailed();
    error SwapOutputTooLow(uint256 received, uint256 minimum);
    error UsdcTransferFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier nonReentrant() {
        if (_status == 2) revert Reentrant();
        _status = 2;
        _;
        _status = 1;
    }

    constructor(address provider_, address implementation_, address authority_) {
        if (provider_ == address(0) || implementation_ == address(0) || authority_ == address(0)) {
            revert ZeroAddress();
        }
        if (IDrawdownBridgeAuthority(authority_).implementation() != implementation_) revert WrongRoute();
        owner = BALLET;
        provider = provider_;
        implementation = implementation_;
        authority = authority_;
        expiresAt = block.timestamp + TERM;
    }

    /// @notice Lower or raise the WETH draw limit; it can never pass the
    ///         lifetime cap.
    function setDrawLimit(uint256 newLimit) external onlyOwner {
        if (newLimit == 0) revert ZeroAmount();
        if (newLimit > lifetimeCapWeth) revert LimitAboveCeiling(newLimit, lifetimeCapWeth);
        emit DrawLimitSet(drawLimit, newLimit);
        drawLimit = newLimit;
    }

    /// @notice Raise the lifetime WETH cap before any draw is recorded. The
    ///         ceiling is the deed's 630 ETH face value. A new cap below the
    ///         current draw limit also lowers that limit.
    function setLifetimeCap(uint256 newCap) external onlyOwner {
        if (drawnWeth != 0) revert DrawAlreadyRecorded(drawnWeth);
        if (newCap == 0) revert ZeroAmount();
        if (newCap > DEED_VALUE_ETH) revert LimitAboveCeiling(newCap, DEED_VALUE_ETH);
        emit LifetimeCapSet(lifetimeCapWeth, newCap);
        lifetimeCapWeth = newCap;
        if (drawLimit > newCap) {
            emit DrawLimitSet(drawLimit, newCap);
            drawLimit = newCap;
        }
    }

    /// @notice Borrow WETH against the provider's Aave collateral through its
    ///         WETH delegation and deliver the WETH to Ballet atomically.
    function drawWETH(uint256 amountWad) external onlyOwner nonReentrant {
        _draw(amountWad, false);
    }

    /// @notice Same draw, unwinding the borrowed WETH into ETH for Ballet.
    function drawETH(uint256 amountWad) external onlyOwner nonReentrant {
        _draw(amountWad, true);
    }

    /// @notice Borrow WETH against the provider's Aave collateral through its
    ///         WETH delegation, swap it to USDC on the fixed Uniswap V3
    ///         WETH/USDC pool and settle the USDC to Ballet atomically. Any
    ///         borrow, swap or transfer failure reverts the whole transaction,
    ///         including the Aave debt and the authority draw record.
    function drawUSDC(uint256 amountWad, uint256 minUsdcOut, uint256 deadline) external onlyOwner nonReentrant {
        _drawUsdc(amountWad, minUsdcOut, deadline);
    }

    function _validateDraw(uint256 amountWad) private view returns (uint256 healthBefore) {
        if (block.timestamp >= expiresAt) revert Expired();
        if (amountWad == 0) revert ZeroAmount();
        if (drawnWeth + amountWad > drawLimit) revert DrawLimitExceeded(drawnWeth + amountWad, drawLimit);
        if (IDrawdownBridgeAuthority(authority).recorder() != address(this)) revert WrongRoute();
        if (!IDrawdownBridgeAuthority(authority).enforced(block.timestamp)) revert Expired();
        uint256 delegation = IDrawdownBridgeDebt(WETH_DEBT).borrowAllowance(provider, address(this));
        if (delegation < amountWad) revert DelegationMissing(provider, delegation, amountWad);
        (uint256 collateralBase,,,,, uint256 healthBefore_) = IDrawdownBridgePool(POOL).getUserAccountData(provider);
        if (collateralBase == 0) revert NoCollateral();
        if (healthBefore_ < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(healthBefore_);
        return healthBefore_;
    }

    function _draw(uint256 amountWad, bool asEth) private {
        uint256 healthBefore = _validateDraw(amountWad);
        uint256 beforeDebt = IDrawdownBridgeDebt(WETH_DEBT).balanceOf(provider);
        uint256 wethBefore = IDrawdownBridgeToken(WETH).balanceOf(address(this));
        IDrawdownBridgePool(POOL).borrow(WETH, amountWad, 2, 0, provider);
        uint256 received = IDrawdownBridgeToken(WETH).balanceOf(address(this)) - wethBefore;
        if (received != amountWad) revert BorrowDeltaMismatch(received, amountWad);

        (,,,,, uint256 healthAfter) = IDrawdownBridgePool(POOL).getUserAccountData(provider);
        if (healthAfter < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(healthAfter);

        drawnWeth += amountWad;
        IDrawdownBridgeAuthority(authority).recordDraw(amountWad, beforeDebt);

        if (asEth) {
            IDrawdownBridgeWeth(WETH).withdraw(amountWad);
            uint256 balletBefore = BALLET.balance;
            (bool ok,) = payable(BALLET).call{value: amountWad}("");
            if (!ok) revert EthTransferFailed();
            uint256 settled = BALLET.balance - balletBefore;
            if (settled != amountWad) revert SettlementDeltaMismatch(settled, amountWad);
            emit EthSettled(BALLET, amountWad);
        } else {
            uint256 balletBefore = IDrawdownBridgeToken(WETH).balanceOf(BALLET);
            if (!IDrawdownBridgeToken(WETH).transfer(BALLET, amountWad)) revert TransferFailed();
            uint256 settled = IDrawdownBridgeToken(WETH).balanceOf(BALLET) - balletBefore;
            if (settled != amountWad) revert SettlementDeltaMismatch(settled, amountWad);
        }

        emit WethDrawn(provider, amountWad, drawnWeth, healthBefore, healthAfter);
    }

    function _drawUsdc(uint256 amountWad, uint256 minUsdcOut, uint256 deadline) private {
        if (block.timestamp > deadline) revert DeadlineExpired();
        _validateDraw(amountWad);
        uint256 beforeDebt = IDrawdownBridgeDebt(WETH_DEBT).balanceOf(provider);
        uint256 wethBefore = IDrawdownBridgeToken(WETH).balanceOf(address(this));
        IDrawdownBridgePool(POOL).borrow(WETH, amountWad, 2, 0, provider);
        uint256 received = IDrawdownBridgeToken(WETH).balanceOf(address(this)) - wethBefore;
        if (received != amountWad) revert BorrowDeltaMismatch(received, amountWad);

        (,,,,, uint256 healthAfter) = IDrawdownBridgePool(POOL).getUserAccountData(provider);
        if (healthAfter < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(healthAfter);

        drawnWeth += amountWad;
        IDrawdownBridgeAuthority(authority).recordDraw(amountWad, beforeDebt);

        // Restricted routing: fixed router, fixed WETH/USDC pool fee, recipient
        // is this contract, exact input amount and caller-supplied minimum out.
        if (!IDrawdownBridgeToken(WETH).approve(SWAP_ROUTER, amountWad)) revert SwapApproveFailed();
        uint256 usdcBefore = IDrawdownBridgeToken(USDC).balanceOf(address(this));
        uint256 swapped = ISwapRouterV3(SWAP_ROUTER)
            .exactInputSingle(
                ISwapRouterV3.ExactInputSingleParams({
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
        uint256 usdcReceived = IDrawdownBridgeToken(USDC).balanceOf(address(this)) - usdcBefore;
        if (usdcReceived < minUsdcOut || swapped < minUsdcOut) revert SwapOutputTooLow(usdcReceived, minUsdcOut);

        uint256 balletBefore = IDrawdownBridgeToken(USDC).balanceOf(BALLET);
        if (!IDrawdownBridgeToken(USDC).transfer(BALLET, usdcReceived)) revert UsdcTransferFailed();
        if (IDrawdownBridgeToken(USDC).balanceOf(BALLET) - balletBefore != usdcReceived) {
            revert SettlementDeltaMismatch(usdcReceived, usdcReceived);
        }
        emit UsdcSettled(BALLET, amountWad, usdcReceived, minUsdcOut, deadline);
    }

    /// @notice Repay the provider's WETH variable debt from this contract's
    ///         WETH balance. The amount is capped at the debt Aave reports.
    function repayWETH(uint256 amountWad) external onlyOwner nonReentrant {
        if (amountWad == 0) revert ZeroAmount();

        uint256 beforeDebt = IDrawdownBridgeDebt(WETH_DEBT).balanceOf(provider);
        if (beforeDebt == 0) revert NothingOwed();
        if (amountWad > beforeDebt) amountWad = beforeDebt;

        uint256 balance = IDrawdownBridgeToken(WETH).balanceOf(address(this));
        if (balance < amountWad) revert InsufficientWeth(balance, amountWad);
        if (!IDrawdownBridgeToken(WETH).approve(POOL, amountWad)) revert ApproveFailed();

        uint256 repaid = IDrawdownBridgePool(POOL).repay(WETH, amountWad, 2, provider);
        IDrawdownBridgeAuthority(authority).recordRepay(repaid, beforeDebt);
        emit Repaid(provider, amountWad, repaid);
    }

    /// @notice Deed state read from EWBMintingRightsAuthority: rights #761 and
    ///         #871 (630 ETH stated value, #5919 excluded), the bound account of
    ///         #761 and whether it has code, with the facility limit, drawn WETH
    ///         and the authority's lock expiry.
    function deedStatus()
        external
        view
        returns (
            address deedOwner,
            uint256 tokenId,
            uint256 deedValueEth,
            address boundAccount,
            bool accountDeployed,
            uint256 drawLimitWeth,
            uint256 drawn,
            uint256 expiry
        )
    {
        IDrawdownBridgeAuthority auth = IDrawdownBridgeAuthority(authority);
        (, uint256 authExpiry, uint256 statedValue,,,,) = auth.lockState();
        (address account,) = auth.rightStatus(761);
        deedOwner = BALLET;
        tokenId = 761;
        deedValueEth = statedValue;
        boundAccount = account;
        accountDeployed = account.code.length != 0;
        drawLimitWeth = drawLimit;
        drawn = drawnWeth;
        expiry = authExpiry;
    }

    /// @notice WETH that can be drawn now: the smallest of the remaining draw
    ///         limit, the provider's WETH delegation, Aave's borrow capacity in
    ///         WETH and the WETH reserve liquidity. Zero when collateral is
    ///         absent or the health factor is below the 2.0 floor.
    function availableCredit() external view returns (uint256) {
        if (
            block.timestamp >= expiresAt || IDrawdownBridgeAuthority(authority).recorder() != address(this)
                || !IDrawdownBridgeAuthority(authority).enforced(block.timestamp)
        ) return 0;
        (uint256 collateralBase,, uint256 availableBorrowsBase,,, uint256 healthFactor) =
            IDrawdownBridgePool(POOL).getUserAccountData(provider);
        if (collateralBase == 0 || healthFactor < MIN_HEALTH_FACTOR) return 0;
        uint256 price = IDrawdownBridgeOracle(AAVE_ORACLE).getAssetPrice(WETH);
        if (price == 0) return 0;
        uint256 capacity = (availableBorrowsBase * 1e18) / price;
        uint256 delegation = IDrawdownBridgeDebt(WETH_DEBT).borrowAllowance(provider, address(this));
        uint256 remainingCap = drawLimit > drawnWeth ? drawLimit - drawnWeth : 0;
        uint256 liquidity = IDrawdownBridgeToken(WETH).balanceOf(AWETH);
        uint256 credit = capacity < delegation ? capacity : delegation;
        if (remainingCap < credit) credit = remainingCap;
        if (liquidity < credit) credit = liquidity;
        return credit;
    }

    /// @notice The provider's live Aave position.
    function position(address user)
        external
        view
        returns (
            uint256 collateralBase,
            uint256 debtBase,
            uint256 availableBorrowsBase,
            uint256 liquidationThreshold,
            uint256 ltv,
            uint256 healthFactor_
        )
    {
        return IDrawdownBridgePool(POOL).getUserAccountData(user);
    }

    /// @notice The Aave provider's live WETH variable debt.
    function debt() external view returns (uint256) {
        return IDrawdownBridgeDebt(WETH_DEBT).balanceOf(provider);
    }

    /// @notice The authority's recorder release gate: the provider's WETH debt
    ///         while a draw stands against the bound deed lock, zero once repaid
    ///         or before any draw. EWBMintingRightsAuthority.release() requires a
    ///         readable zero here, so the deed cannot be released or unlocked
    ///         while the loan is open.
    function outstandingByLock(uint256 lockId_) external view returns (uint256) {
        if (lockId_ == 0) return 0;
        (uint256 boundLock,,,,, uint256 drawn,) = IDrawdownBridgeAuthority(authority).lockState();
        if (boundLock != lockId_ || drawn == 0) return 0;
        return IDrawdownBridgeDebt(WETH_DEBT).balanceOf(provider);
    }

    /// @notice The WETH delegation this contract can still consume.
    function allowance() external view returns (uint256) {
        return IDrawdownBridgeDebt(WETH_DEBT).borrowAllowance(provider, address(this));
    }

    receive() external payable {}
}
