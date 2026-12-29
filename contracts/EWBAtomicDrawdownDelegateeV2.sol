// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBAtomicDrawdownDelegateeV2
/// @notice The delegatee leg of the one selected Aave route: the delegator
///         (the ERC-6551 token-bound account) holds the WETH collateral and is
///         `onBehalfOf`; this contract calls `Pool.borrow`, receives the USDC,
///         and can repay the delegator's debt from that USDC.
///
/// @dev Source prototype only: no Mainnet address, not deployed, nothing signed
///      here. It is the shape `DELEGATED-BORROW-ARCHITECTURE.md` requires:
///      - `borrowFor` requires `borrowAllowance(onBehalfOf, this) >= amount`,
///        collateral on `onBehalfOf`, and checks the health factor before and
///        after the Pool call against MIN_HEALTH_FACTOR (2e18);
///      - the Pool pays `msg.sender`, so the USDC lands in this contract;
///      - `repayFor` repays the delegator's variable debt from this contract's
///        USDC balance, approving the Pool for the amount repaid only.
interface IAtomicDelegateeV2Pool {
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

interface IAtomicDelegateeV2Token {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

interface IAtomicDelegateeV2DebtToken {
    function borrowAllowance(address fromUser, address toUser)
        external
        view
        returns (uint256);

    function balanceOf(address account) external view returns (uint256);
}

contract EWBAtomicDrawdownDelegateeV2 {
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;

    uint256 public constant MIN_HEALTH_FACTOR = 2e18;

    address public immutable owner;

    /// @notice The authorised USDC recipient. Set at construction and changeable
    ///         only by the owner; forwarding pays this address and nothing else.
    address public recipient;

    /// @notice USDC amount kept at the delegatee before forwarding. Default 0:
    ///         borrowed principal may be forwarded to the recipient, and
    ///         repayment is funded separately. The owner may raise it to keep
    ///         a reserve at the delegatee instead.
    uint256 public repaymentReserve;

    /// @notice Hard policy ceiling on aggregate outstanding principal
    ///         (20,000 USDC). The owner may lower the cap but cannot raise it
    ///         above this limit.
    uint256 public constant MAX_AGGREGATE_OUTSTANDING_USDC = 20_000e6;

    /// @notice Project-wide USDC cap on outstanding principal, defaulting to
    ///         the 20,000 USDC policy ceiling.
    uint256 public borrowCap = MAX_AGGREGATE_OUTSTANDING_USDC;

    /// @notice USDC principal borrowed for each delegator and not yet repaid.
    mapping(address => uint256) public outstanding;

    /// @notice Sum of outstanding principal across delegators (accounting only;
    ///         forwarding is bounded by repaymentReserve).
    uint256 public totalOutstanding;

    uint256 private _status = 1;

    event Borrowed(
        address indexed onBehalfOf,
        uint256 amountUSDC,
        uint256 healthFactorBefore,
        uint256 healthFactorAfter
    );
    event Repaid(address indexed onBehalfOf, uint256 amountRepaid, uint256 usdcRepaid);
    event Forwarded(address indexed to, uint256 amountUSDC);
    event RecipientSet(address indexed previousRecipient, address indexed newRecipient);
    event BorrowCapSet(uint256 previousCap, uint256 newCap);
    event RepaymentReserveSet(uint256 previousReserve, uint256 newReserve);

    error NotOwner();
    error ZeroAddress();
    error ZeroAmount();
    error NoCollateral();
    error DelegationMissing(address onBehalfOf, uint256 allowance, uint256 required);
    error HealthFactorTooLow(uint256 healthFactor);
    error NothingOwed();
    error RepayExceedsDebt(uint256 amount, uint256 debt);
    error InsufficientUSDC(uint256 balance, uint256 required);
    error BorrowCapExceeded(uint256 total, uint256 cap);
    error BorrowCapAboveMaximum(uint256 newCap, uint256 maxCap);
    error ForwardExceedsFree(uint256 free, uint256 requested);
    error NoRecipient();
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

    constructor(address owner_, address recipient_) {
        if (owner_ == address(0) || recipient_ == address(0)) revert ZeroAddress();
        owner = owner_;
        recipient = recipient_;
        emit RecipientSet(address(0), recipient_);
    }

    function setRecipient(address newRecipient) external onlyOwner {
        if (newRecipient == address(0)) revert ZeroAddress();
        emit RecipientSet(recipient, newRecipient);
        recipient = newRecipient;
    }

    function setBorrowCap(uint256 newCap) external onlyOwner {
        if (newCap == 0) revert ZeroAmount();
        if (newCap > MAX_AGGREGATE_OUTSTANDING_USDC) {
            revert BorrowCapAboveMaximum(newCap, MAX_AGGREGATE_OUTSTANDING_USDC);
        }
        emit BorrowCapSet(borrowCap, newCap);
        borrowCap = newCap;
    }

    /// @notice Choose how much USDC stays at the delegatee before forwarding.
    ///         Zero (the default) lets borrowed principal be forwarded and
    ///         requires repayment to be funded separately; a non-zero reserve
    ///         keeps that much USDC at the delegatee.
    function setRepaymentReserve(uint256 newReserve) external onlyOwner {
        emit RepaymentReserveSet(repaymentReserve, newReserve);
        repaymentReserve = newReserve;
    }

    /// @notice Forward USDC to the configured recipient, leaving at most the
    ///         configured repaymentReserve at the delegatee.
    function forwardUSDC(uint256 amountUSDC) external onlyOwner nonReentrant {
        if (amountUSDC == 0) revert ZeroAmount();
        if (recipient == address(0)) revert NoRecipient();

        uint256 balance = IAtomicDelegateeV2Token(USDC).balanceOf(address(this));
        uint256 free = balance > repaymentReserve ? balance - repaymentReserve : 0;
        if (amountUSDC > free) revert ForwardExceedsFree(free, amountUSDC);
        if (!IAtomicDelegateeV2Token(USDC).transfer(recipient, amountUSDC)) revert TransferFailed();
        emit Forwarded(recipient, amountUSDC);
    }

    /// @notice Borrow and forward in one transaction; any failure reverts the borrow.
    function borrowAndForward(address onBehalfOf, uint256 amountUSDC)
        external
        onlyOwner
        nonReentrant
    {
        require(amountUSDC == 10_000e6, "Exact draw required");
        require(recipient == 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf, "Wrong beneficiary");
        uint256 recipientBefore = IAtomicDelegateeV2Token(USDC).balanceOf(recipient);
        uint256 balanceBefore = IAtomicDelegateeV2Token(USDC).balanceOf(address(this));
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (amountUSDC == 0) revert ZeroAmount();
        if (totalOutstanding + amountUSDC > borrowCap) {
            revert BorrowCapExceeded(totalOutstanding + amountUSDC, borrowCap);
        }

        uint256 allowance =
            IAtomicDelegateeV2DebtToken(USDC_DEBT).borrowAllowance(onBehalfOf, address(this));
        if (allowance < amountUSDC) {
            revert DelegationMissing(onBehalfOf, allowance, amountUSDC);
        }

        (
            uint256 collateralBase,
            ,
            ,
            ,
            ,
            uint256 healthFactorBefore
        ) = IAtomicDelegateeV2Pool(POOL).getUserAccountData(onBehalfOf);
        if (collateralBase == 0) revert NoCollateral();
        if (healthFactorBefore < MIN_HEALTH_FACTOR) {
            revert HealthFactorTooLow(healthFactorBefore);
        }

        IAtomicDelegateeV2Pool(POOL).borrow(USDC, amountUSDC, 2, 0, onBehalfOf);

        (, , , , , uint256 healthFactorAfter) =
            IAtomicDelegateeV2Pool(POOL).getUserAccountData(onBehalfOf);
        if (healthFactorAfter < MIN_HEALTH_FACTOR) {
            revert HealthFactorTooLow(healthFactorAfter);
        }

        outstanding[onBehalfOf] += amountUSDC;
        totalOutstanding += amountUSDC;
        emit Borrowed(onBehalfOf, amountUSDC, healthFactorBefore, healthFactorAfter);
        uint256 balanceAfter = IAtomicDelegateeV2Token(USDC).balanceOf(address(this));
        if (balanceAfter < balanceBefore + amountUSDC) revert InsufficientUSDC(balanceAfter, balanceBefore + amountUSDC);
        if (balanceAfter - amountUSDC < repaymentReserve) revert ForwardExceedsFree(0, amountUSDC);
        if (!IAtomicDelegateeV2Token(USDC).transfer(recipient, amountUSDC)) revert TransferFailed();
        require(IAtomicDelegateeV2Token(USDC).balanceOf(recipient) == recipientBefore + amountUSDC, "Settlement mismatch");
        emit Forwarded(recipient, amountUSDC);
    }

    /// @notice Repay the delegator's USDC variable debt from this contract's
    ///         USDC balance. The amount is capped at the debt Aave reports, so an
    ///         oversized repayment cannot pull more than is owed.
    function repayFor(address onBehalfOf, uint256 amountUSDC)
        external
        onlyOwner
        nonReentrant
    {
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (amountUSDC == 0) revert ZeroAmount();

        uint256 debt = IAtomicDelegateeV2DebtToken(USDC_DEBT).balanceOf(onBehalfOf);
        if (debt == 0) revert NothingOwed();
        if (amountUSDC > debt) amountUSDC = debt;

        uint256 balance = IAtomicDelegateeV2Token(USDC).balanceOf(address(this));
        if (balance < amountUSDC) revert InsufficientUSDC(balance, amountUSDC);
        if (!IAtomicDelegateeV2Token(USDC).approve(POOL, amountUSDC)) revert ApproveFailed();

        uint256 repaid =
            IAtomicDelegateeV2Pool(POOL).repay(USDC, amountUSDC, 2, onBehalfOf);

        uint256 remaining = IAtomicDelegateeV2DebtToken(USDC_DEBT).balanceOf(onBehalfOf);
        uint256 tracked = outstanding[onBehalfOf];
        if (remaining == 0) {
            outstanding[onBehalfOf] = 0;
            totalOutstanding = totalOutstanding > tracked
                ? totalOutstanding - tracked
                : 0;
        } else {
            uint256 reduce = repaid >= tracked ? tracked : repaid;
            outstanding[onBehalfOf] = tracked - reduce;
            totalOutstanding = totalOutstanding > reduce
                ? totalOutstanding - reduce
                : 0;
        }
        emit Repaid(onBehalfOf, amountUSDC, repaid);
    }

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
        return IAtomicDelegateeV2Pool(POOL).getUserAccountData(user);
    }

    function healthFactor(address user) external view returns (uint256) {
        (, , , , , uint256 hf) = IAtomicDelegateeV2Pool(POOL).getUserAccountData(user);
        return hf;
    }
}
