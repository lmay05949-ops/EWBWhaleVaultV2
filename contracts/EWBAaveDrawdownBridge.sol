// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBAaveDrawdownBridge
/// @notice The missing Aave delegatee leg for the EWB -> Aave financing bridge:
///         the configured collateral provider is the debtor (`onBehalfOf`) and
///         has delegated USDC borrowing to this contract; this contract borrows
///         from Aave V3 Pool and settles the borrowed USDC to Ballet in one
///         atomic transaction, checking the balance deltas and the health
///         factor before and after the borrow.
///
/// @dev Source only: not deployed and nothing signed here. It is the deployed
///      shape the audit found missing, because the deployed DeltaNeutralVault
///      0x6EF4... cannot borrow USDC (no USDC address in its bytecode) and the
///      prototypes EWBDrawdownVault / EWBCollectiveCreditWrapper have no
///      Mainnet address. Terms follow the agreed configuration: beneficiary
///      Ballet, minimum health factor 2.0, initial draw limit 10,000 USDC,
///      lifetime cap 500,000 USDC, term 730 days.
interface IDrawdownBridgePool {
    function borrow(
        address asset,
        uint256 amount,
        uint256 interestRateMode,
        uint16 referralCode,
        address onBehalfOf
    ) external;

    function repay(
        address asset,
        uint256 amount,
        uint256 interestRateMode,
        address onBehalfOf
    ) external returns (uint256);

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

interface IDrawdownBridgeDebt {
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}

contract EWBAaveDrawdownBridge {
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;

    uint256 public constant MIN_HEALTH_FACTOR = 2e18;
    uint256 public constant INITIAL_DRAW_LIMIT_USDC = 10_000e6;
    uint256 public constant LIFETIME_CAP_USDC = 500_000e6;
    uint256 public constant TERM = 730 days;

    address public immutable owner;
    address public immutable provider;
    uint256 public immutable expiresAt;

    uint256 public drawLimit = INITIAL_DRAW_LIMIT_USDC;
    uint256 public drawn;

    uint256 private _status = 1;

    event Drawn(
        address indexed provider,
        uint256 amountUSDC,
        uint256 totalDrawn,
        uint256 healthFactorBefore,
        uint256 healthFactorAfter
    );
    event Repaid(address indexed provider, uint256 amountUSDC, uint256 usdcRepaid);
    event DrawLimitSet(uint256 previousLimit, uint256 newLimit);

    error NotOwner();
    error ZeroAddress();
    error ZeroAmount();
    error Expired();
    error NoCollateral();
    error DelegationMissing(address provider, uint256 allowance, uint256 required);
    error HealthFactorTooLow(uint256 healthFactor);
    error DrawLimitExceeded(uint256 requestedTotal, uint256 limit);
    error LimitAboveCeiling(uint256 newLimit, uint256 ceiling);
    error BorrowDeltaMismatch(uint256 received, uint256 expected);
    error SettlementDeltaMismatch(uint256 received, uint256 expected);
    error NothingOwed();
    error InsufficientUSDC(uint256 balance, uint256 required);
    error ApproveFailed();
    error TransferFailed();
    error Reentrant();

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

    constructor(address provider_) {
        if (provider_ == address(0)) revert ZeroAddress();
        owner = BALLET;
        provider = provider_;
        expiresAt = block.timestamp + TERM;
    }

    /// @notice Lower or raise the draw limit; it can never pass the lifetime cap.
    function setDrawLimit(uint256 newLimit) external onlyOwner {
        if (newLimit == 0) revert ZeroAmount();
        if (newLimit > LIFETIME_CAP_USDC) revert LimitAboveCeiling(newLimit, LIFETIME_CAP_USDC);
        emit DrawLimitSet(drawLimit, newLimit);
        drawLimit = newLimit;
    }

    /// @notice Borrow USDC against the provider's Aave collateral through its
    ///         delegation and pay the borrowed USDC to Ballet atomically.
    function draw(uint256 amountUSDC) external onlyOwner nonReentrant {
        if (block.timestamp >= expiresAt) revert Expired();
        if (amountUSDC == 0) revert ZeroAmount();
        if (drawn + amountUSDC > drawLimit) revert DrawLimitExceeded(drawn + amountUSDC, drawLimit);

        uint256 allowance = IDrawdownBridgeDebt(USDC_DEBT).borrowAllowance(provider, address(this));
        if (allowance < amountUSDC) revert DelegationMissing(provider, allowance, amountUSDC);

        (uint256 collateralBase,,,,, uint256 healthBefore) = IDrawdownBridgePool(POOL).getUserAccountData(provider);
        if (collateralBase == 0) revert NoCollateral();
        if (healthBefore < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(healthBefore);

        uint256 balanceBefore = IDrawdownBridgeToken(USDC).balanceOf(address(this));
        IDrawdownBridgePool(POOL).borrow(USDC, amountUSDC, 2, 0, provider);
        uint256 received = IDrawdownBridgeToken(USDC).balanceOf(address(this)) - balanceBefore;
        if (received != amountUSDC) revert BorrowDeltaMismatch(received, amountUSDC);

        (,,,,, uint256 healthAfter) = IDrawdownBridgePool(POOL).getUserAccountData(provider);
        if (healthAfter < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(healthAfter);

        drawn += amountUSDC;

        uint256 balletBefore = IDrawdownBridgeToken(USDC).balanceOf(BALLET);
        if (!IDrawdownBridgeToken(USDC).transfer(BALLET, amountUSDC)) revert TransferFailed();
        uint256 settled = IDrawdownBridgeToken(USDC).balanceOf(BALLET) - balletBefore;
        if (settled != amountUSDC) revert SettlementDeltaMismatch(settled, amountUSDC);

        emit Drawn(provider, amountUSDC, drawn, healthBefore, healthAfter);
    }

    /// @notice Repay the provider's USDC variable debt from this contract's
    ///         USDC balance. The amount is capped at the debt Aave reports.
    function repay(uint256 amountUSDC) external onlyOwner nonReentrant {
        if (amountUSDC == 0) revert ZeroAmount();

        uint256 debt = IDrawdownBridgeDebt(USDC_DEBT).balanceOf(provider);
        if (debt == 0) revert NothingOwed();
        if (amountUSDC > debt) amountUSDC = debt;

        uint256 balance = IDrawdownBridgeToken(USDC).balanceOf(address(this));
        if (balance < amountUSDC) revert InsufficientUSDC(balance, amountUSDC);
        if (!IDrawdownBridgeToken(USDC).approve(POOL, amountUSDC)) revert ApproveFailed();

        uint256 repaid = IDrawdownBridgePool(POOL).repay(USDC, amountUSDC, 2, provider);
        emit Repaid(provider, amountUSDC, repaid);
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

    /// @notice The provider's live USDC variable debt.
    function debt() external view returns (uint256) {
        return IDrawdownBridgeDebt(USDC_DEBT).balanceOf(provider);
    }

    /// @notice The delegation this contract can still consume.
    function allowance() external view returns (uint256) {
        return IDrawdownBridgeDebt(USDC_DEBT).borrowAllowance(provider, address(this));
    }
}
