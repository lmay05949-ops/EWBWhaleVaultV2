// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBCreditBridge
/// @notice The USDC credit bridge for an EWBWhaleVault minting-rights lock. The
///         oracle establishes a valuation, the vault records the lock, and this
///         bridge enforces the lending terms and records the USDC obligation.
///
/// @dev Read this before deploying:
///      - Aave is not part of this contract. Nothing here reads an Aave Pool,
///        aUSDC, aToken or a borrow allowance.
///      - The 315 ETH face is a recorded valuation, not ETH held and not USDC:
///        nothing here treats it as redeemable ETH or as a Circle guarantee.
///        USDC comes only from `fundingAddress`, under the facility agreement
///        between the owner and Circle (or another USDC provider), and is moved
///        by `USDC.transferFrom(fundingAddress, borrower, amount)`, so the
///        funding address must approve this bridge first.
///      - Circle is not a party to this contract. The five ledger categories
///        (issued or held by Circle, received by the project, allocated to
///        borrowers, outstanding debt, repaid) are read on the page from the
///        USDC balances and this contract's totals; Circle-held USDC has no
///        address here and stays Unavailable.
///      - `beforeUnlock(lockId)` and `beforeWithdraw(lockId)` are the guard to
///        call before the vault unlocks a financed lock: they revert while any
///        USDC is outstanding. The vault's own unlockMintingRights is the
///        owner's and does not call this bridge unless the owner does, and the
///        ERC-6551 ring-fence is a separate contract that is not consulted.
///      - One lock is financed at most once at a time: `finance` reverts
///        LockAlreadyFinanced while the lock's last loan is open. After full
///        repayment (or a write-off) the lock can be financed again as a new
///        round with its own loan ID.
///      - `markDefault` is owner-only and only after `dueAt`. A defaulted loan
///        can be repaid with `repay` or `repayFor` (recorded as recovered
///        USDC), or written off by the owner when the collateral is to be
///        taken under the separate agreement. This contract moves no ETH, no
///        NFT and no collateral.
///      - Configuration is owner-only and is refused while USDC is outstanding,
///        so `usdc` and `fundingAddress` cannot change under an open loan.
///      - Not audited and not deployed.
interface IEWBWhaleVaultBridgeView {
    function getLock(uint256 lockId)
        external
        view
        returns (
            uint256[] memory tokenIds,
            uint256 faceValueETH,
            uint256 faceValueUSD,
            uint256 lockedAt,
            uint256 expiresAt,
            bool active,
            string memory purpose
        );

    function oracle() external view returns (address);

    function tokenTiers(uint256 tokenId) external view returns (uint8 tier, bool assigned);

    function calculateFaceValue(uint256[] calldata tokenIds)
        external
        view
        returns (uint256 faceETH, uint256 faceUSD);
}

// ── The deed authority gate ───────────────────────────────────────────────
/// @notice The deed record the bridge requires before any USDC is released:
///         a bound deed (deedHash != 0), enforced at the current block, over
///         this bridge's own vault.
interface IDeedAuthorityGate {
    function enforced(uint256 minExpiry) external view returns (bool);
    function vault() external view returns (address);
    function deedHash() external view returns (bytes32);
}

/// @notice The fresh tiered oracle (`EWBFloorOracleFresh`): one floor per tier.
///         Its `TIER_COUNT()` getter is how the bridge recognises it; the old
///         single-floor oracle does not answer it.
interface IEWBTieredOracleBridgeView {
    function TIER_COUNT() external view returns (uint8);
    function getTierFloorETH(uint8 tier) external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
}

/// @notice The old single-floor oracle (`EWBGorillaOracle`), kept for the
///         legacy path when the configured oracle has no `TIER_COUNT()`.
interface IEWBGorillaOracleBridgeView {
    function getFloorPriceETH() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
    function useManualFloor() external view returns (bool);
    function manualFloorSetAt() external view returns (uint256);
    function manualFloorMaxAge() external view returns (uint256);
}

interface IERC20BridgeView {
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
    function decimals() external view returns (uint8);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// @notice The lifecycle vault (`EWBWhaleVaultLifecycle`). Its `LOCK_TERM()` is
///         how the bridge recognises it: the vault is the final authority on
///         collateral release, and the bridge reports every loan event to it.
interface IEWBLifecycleVaultBridgeView {
    function LOCK_TERM() external view returns (uint256);
    function reportFinancing(
        uint256 lockId,
        uint256 loanId,
        uint256 principalUsdc,
        uint256 dueAt
    ) external;
    function reportRepayment(uint256 lockId, uint256 amountUsdc) external;
    function recordDefault(uint256 lockId) external;
    function recordRecovery(uint256 lockId, uint256 amountUsdc, bytes32 recoveryRef) external;
    function recordWriteOff(uint256 lockId, uint256 amountUsdc) external;
    function resolveLock(uint256 lockId) external;
}

contract EWBCreditBridge {
    struct Loan {
        uint256 lockId;
        address borrower;
        uint256 principalUsdc;
        uint256 outstandingUsdc;
        uint256 repaidUsdc;
        uint256 recoveredUsdc;
        uint256 writtenOffUsdc;
        uint256 faceValueETH;
        uint256 faceValueUSD;
        uint256 fundedAt;
        uint256 dueAt;
        bool closed;
        bool defaulted;
    }

    /// @notice One funding round: the eight steps the bridge runs per round are
    ///         (1) verify the lock and (2) its oracle valuation, (3) confirm the
    ///         facility's USDC balance, (4) release the approved USDC,
    ///         (5) record the borrower obligation, (6) receive repayment,
    ///         (7) reconcile USDC and outstanding debt, and (8) permit another
    ///         round only when the collateral and debt checks pass. A round is
    ///         opened by `finance` (steps 1-5 in one transaction), closed by
    ///         repayment, recovery or write-off (step 6), reconciled by
    ///         `reconcileRound` or automatically when the next round opens
    ///         (step 7), and the next round is gated by `nextRoundAllowed`
    ///         (step 8). Nothing here moves ETH or collateral.
    enum RoundState {
        None,
        Open,
        Reconciled
    }

    struct Round {
        uint256 roundId;
        uint256 lockId;
        uint256 loanId;
        address borrower;
        uint256 principalUsdc;
        uint256 faceValueETH;
        uint256 faceValueUSD;
        uint256 floorETH;
        uint256 ethUsd;
        uint256 maxCreditUsdc;
        uint256 facilityUsdcBefore;
        uint256 openedAt;
        uint256 reconciledAt;
        uint256 facilityUsdcAtReconcile;
        uint256 totalOutstandingAtReconcile;
        RoundState state;
    }

    address public owner;
    address public vault;
    address public oracle;
    address public usdc;
    address public fundingAddress;
    /// @notice The deed authority whose enforced deed must hold before a draw.
    address public deedAuthority;
    uint256 public ltvBps;
    uint256 public maxPerLockUsdc;
    uint256 public maxDeviationBps;
    uint256 public termSeconds;
    uint256 public usdcDecimals;
    bool public paused;

    uint256 public loanCount;
    mapping(uint256 => Loan) private _loans;
    mapping(uint256 => uint256) public outstandingByLock;
    mapping(uint256 => uint256) public lastLoanByLock;

    uint256 public roundCount;
    mapping(uint256 => Round) private _rounds;
    mapping(uint256 => uint256) public lastRoundByLock;
    mapping(uint256 => uint256) public roundsByLock;

    /// @notice The face the vault's onLock callback notified for a lock; cleared
    ///         by onUnlock. Zero when no lock callback is recorded.
    mapping(uint256 => uint256) public callbackFaceETH;

    uint256 public totalPrincipalUsdc;
    uint256 public totalOutstandingUsdc;
    uint256 public totalRepaidUsdc;
    uint256 public totalRecoveredUsdc;
    uint256 public totalWrittenOffUsdc;

    bool private _entered;

    event ConfigUpdated(address indexed account, uint256 value);
    event Financed(
        uint256 indexed loanId,
        uint256 indexed lockId,
        address indexed borrower,
        uint256 principalUsdc,
        uint256 faceValueETH,
        uint256 faceValueUSD,
        uint256 dueAt,
        uint256 floorETH,
        uint256 ethUsd
    );
    event Repaid(
        uint256 indexed loanId,
        uint256 indexed lockId,
        address indexed payer,
        uint256 amountUsdc,
        uint256 outstandingUsdc,
        bool recovered
    );
    event RoundOpened(
        uint256 indexed roundId,
        uint256 indexed loanId,
        uint256 indexed lockId,
        address borrower,
        uint256 principalUsdc,
        uint256 maxCreditUsdc,
        uint256 facilityUsdcBefore
    );
    event RoundReconciled(
        uint256 indexed roundId,
        uint256 indexed lockId,
        uint256 facilityUsdc,
        uint256 totalOutstandingUsdc
    );
    event Defaulted(uint256 indexed loanId, uint256 indexed lockId, uint256 outstandingUsdc);
    event WrittenOff(uint256 indexed loanId, uint256 indexed lockId, uint256 amountUsdc);
    event LoanClosedEvent(uint256 indexed loanId, uint256 indexed lockId);
    event PausedStateChanged(bool paused);
    event VaultLockNotified(uint256 indexed lockId, uint256 faceValueETH, uint256 vaultFaceETH);
    event VaultUnlockNotified(uint256 indexed lockId);

    error NotOwner();
    error ZeroAddress();
    error ZeroValue();
    error InvalidBps();
    error InvalidTerm();
    error InvalidDecimals();
    error UsdcDecimalsUnavailable();
    error NotConfigured();
    error DeedAuthorityNotSet();
    error DeedNotEnforced();
    error DeedVaultMismatch(address deedVault);
    error ContractPaused();
    error DebtOutstanding();
    error Reentrant();
    error LockNotFound(uint256 lockId);
    error LockNotActive(uint256 lockId);
    error LockExpired(uint256 lockId, uint256 expiresAt);
    error NoTokens(uint256 lockId);
    error ZeroFace(uint256 lockId);
    error VaultOracleMismatch(address vaultOracle, address configuredOracle);
    error OracleFloorZero();
    error OraclePriceZero();
    error OracleFloorStale(uint256 setAt, uint256 maxAge);
    error PriceDeviation(uint256 perTokenFaceETH, uint256 floorETH, uint256 maxDeviationBps);
    error AboveLtv(uint256 principalUsdc, uint256 maxCreditUsdc);
    error AbovePerLockCap(uint256 principalUsdc, uint256 capUsdc);
    error InsufficientFacilityUsdc(uint256 principalUsdc, uint256 balanceUsdc);
    error UsdcTransferFailed();
    error UsdcTransferMismatch(uint256 beforeUsdc, uint256 afterUsdc, uint256 amountUsdc);
    error LockAlreadyFinanced(uint256 lockId, uint256 openLoanId);
    error LoanNotFound(uint256 loanId);
    error LoanClosed(uint256 loanId);
    error ZeroRepay();
    error AboveOutstanding(uint256 amountUsdc, uint256 outstandingUsdc);
    error AlreadyDefaulted(uint256 loanId);
    error NotDueYet(uint256 dueAt);
    error NotDefaulted(uint256 loanId);
    error NotVault();
    error CallbackFaceMismatch(uint256 vaultFaceETH, uint256 callbackFaceETH);
    error TierNotAssigned(uint256 tokenId);
    error InvalidTier(uint8 tier);
    error VaultReportFailed(uint256 lockId);
    error RoundNotFound(uint256 roundId);
    error RoundAlreadyReconciled(uint256 roundId);
    error RoundNotClosed(uint256 roundId, uint256 outstandingUsdc);
    error RoundDebtOutstanding(uint256 lockId, uint256 outstandingUsdc);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @notice `finance` is callable by the owner or by the configured vault:
    ///         the vault's `bindAndFinance` binds the right and calls `finance`
    ///         in one transaction, so the bind and the loan succeed or revert
    ///         together. No other caller is allowed, and the owner's own route
    ///         is unchanged. The vault is the one set with `setVault`, and it
    ///         only calls after checking that this bridge is its `creditBridge`.
    modifier onlyOwnerOrVault() {
        if (msg.sender != owner && msg.sender != vault) revert NotOwner();
        _;
    }

    modifier noDebt() {
        if (totalOutstandingUsdc != 0) revert DebtOutstanding();
        _;
    }

    modifier nonReentrant() {
        if (_entered) revert Reentrant();
        _entered = true;
        _;
        _entered = false;
    }

    constructor() {
        owner = msg.sender;
        ltvBps = 3000;
        maxDeviationBps = 500;
        termSeconds = 365 days;
    }

    // ── Configuration: owner-only, refused while USDC debt is outstanding ──

    function setVault(address vault_) external onlyOwner noDebt {
        if (vault_ == address(0)) revert ZeroAddress();
        vault = vault_;
        emit ConfigUpdated(vault_, 0);
    }

    function setOracle(address oracle_) external onlyOwner noDebt {
        if (oracle_ == address(0)) revert ZeroAddress();
        oracle = oracle_;
        emit ConfigUpdated(oracle_, 0);
    }

    function setUsdc(address usdc_) external onlyOwner noDebt {
        if (usdc_ == address(0)) revert ZeroAddress();
        if (usdc_.code.length == 0) revert UsdcDecimalsUnavailable();
        try IERC20BridgeView(usdc_).decimals() returns (uint8 d) {
            if (d == 0) revert InvalidDecimals();
            usdcDecimals = d;
        } catch {
            revert UsdcDecimalsUnavailable();
        }
        usdc = usdc_;
        emit ConfigUpdated(usdc_, usdcDecimals);
    }

    function setFundingAddress(address fundingAddress_) external onlyOwner noDebt {
        if (fundingAddress_ == address(0)) revert ZeroAddress();
        fundingAddress = fundingAddress_;
        emit ConfigUpdated(fundingAddress_, 0);
    }

    /// @notice Point the bridge at the deed authority. One-time wiring: the
    ///         authority must be a contract whose `vault()` is this bridge's
    ///         vault, so a deed on another vault can never satisfy the gate.
    function setDeedAuthority(address deedAuthority_) external onlyOwner noDebt {
        if (deedAuthority_ == address(0) || deedAuthority_.code.length == 0) revert ZeroAddress();
        if (deedAuthority != address(0)) revert ZeroAddress();
        if (vault == address(0)) revert NotConfigured();
        address deedVault = IDeedAuthorityGate(deedAuthority_).vault();
        if (deedVault != vault) revert DeedVaultMismatch(deedVault);
        deedAuthority = deedAuthority_;
        emit ConfigUpdated(deedAuthority_, 1);
    }

    function setLtvBps(uint256 ltvBps_) external onlyOwner noDebt {
        if (ltvBps_ == 0 || ltvBps_ > 10000) revert InvalidBps();
        ltvBps = ltvBps_;
        emit ConfigUpdated(msg.sender, ltvBps_);
    }

    function setMaxPerLockUsdc(uint256 maxPerLockUsdc_) external onlyOwner noDebt {
        if (maxPerLockUsdc_ == 0) revert ZeroValue();
        maxPerLockUsdc = maxPerLockUsdc_;
        emit ConfigUpdated(msg.sender, maxPerLockUsdc_);
    }

    function setMaxDeviationBps(uint256 maxDeviationBps_) external onlyOwner noDebt {
        if (maxDeviationBps_ > 10000) revert InvalidBps();
        maxDeviationBps = maxDeviationBps_;
        emit ConfigUpdated(msg.sender, maxDeviationBps_);
    }

    function setTermSeconds(uint256 termSeconds_) external onlyOwner noDebt {
        if (termSeconds_ == 0) revert InvalidTerm();
        termSeconds = termSeconds_;
        emit ConfigUpdated(msg.sender, termSeconds_);
    }

    function pause() external onlyOwner {
        paused = true;
        emit PausedStateChanged(true);
    }

    function unpause() external onlyOwner {
        paused = false;
        emit PausedStateChanged(false);
    }

    // ── Lending ──────────────────────────────────────────────────────────

    /// @notice Release USDC from the funding address to a borrower against an
    ///         active vault lock, after the oracle valuation, the deviation rule,
    ///         the LTV and the per-lock cap all pass. Records the loan on chain.
    ///         Callable by the owner or by the configured vault (the vault's
    ///         `bindAndFinance` calls it in the binding transaction).
    function finance(uint256 lockId, address borrower, uint256 principalUsdc)
        external
        onlyOwnerOrVault
        nonReentrant
        returns (uint256 loanId)
    {
        if (paused) revert ContractPaused();
        if (borrower == address(0)) revert ZeroAddress();
        if (principalUsdc == 0) revert ZeroValue();
        _requireConfigured();
        _requireDeed();

        {
            uint256 openLoanId = lastLoanByLock[lockId];
            if (openLoanId != 0 && !_loans[openLoanId].closed) {
                revert LockAlreadyFinanced(lockId, openLoanId);
            }
            if (outstandingByLock[lockId] != 0) {
                revert LockAlreadyFinanced(lockId, openLoanId);
            }
        }

        // Step 7 of the previous round and step 8 of the loop: another round
        // opens only when no debt stands on the lock and the previous round is
        // reconciled. `_reconcilePreviousRound` reverts otherwise.
        _reconcilePreviousRound(lockId);

        // Step 3: the facility's USDC balance before the release, recorded on
        // the round so the page can show it was confirmed for this principal.
        uint256 facilityUsdcBefore = IERC20BridgeView(usdc).balanceOf(fundingAddress);

        (uint256 faceETH, uint256 faceUSD, uint256 floorETH, uint256 ethUsd) =
            _draw(lockId, borrower, principalUsdc);

        loanCount += 1;
        loanId = loanCount;
        Loan memory loan = Loan({
            lockId: lockId,
            borrower: borrower,
            principalUsdc: principalUsdc,
            outstandingUsdc: principalUsdc,
            repaidUsdc: 0,
            recoveredUsdc: 0,
            writtenOffUsdc: 0,
            faceValueETH: faceETH,
            faceValueUSD: faceUSD,
            fundedAt: block.timestamp,
            dueAt: block.timestamp + termSeconds,
            closed: false,
            defaulted: false
        });
        _loans[loanId] = loan;
        lastLoanByLock[lockId] = loanId;
        outstandingByLock[lockId] += principalUsdc;
        totalPrincipalUsdc += principalUsdc;
        totalOutstandingUsdc += principalUsdc;

        // Step 5: the borrower obligation is recorded on chain in the loan and
        // as this round's record; the round is Open until it is reconciled.
        {
            uint256 maxCreditUsdc = _maxCreditUsdc(faceETH, ethUsd);
            roundCount += 1;
            uint256 roundId = roundCount;
            _rounds[roundId] = Round({
                roundId: roundId,
                lockId: lockId,
                loanId: loanId,
                borrower: borrower,
                principalUsdc: principalUsdc,
                faceValueETH: faceETH,
                faceValueUSD: faceUSD,
                floorETH: floorETH,
                ethUsd: ethUsd,
                maxCreditUsdc: maxCreditUsdc,
                facilityUsdcBefore: facilityUsdcBefore,
                openedAt: block.timestamp,
                reconciledAt: 0,
                facilityUsdcAtReconcile: 0,
                totalOutstandingAtReconcile: 0,
                state: RoundState.Open
            });
            lastRoundByLock[lockId] = roundId;
            roundsByLock[lockId] += 1;
            emit RoundOpened(
                roundId,
                loanId,
                lockId,
                borrower,
                principalUsdc,
                maxCreditUsdc,
                facilityUsdcBefore
            );
        }

        if (_isLifecycleVault()) {
            _report(
                abi.encodeWithSelector(
                    IEWBLifecycleVaultBridgeView.reportFinancing.selector,
                    lockId,
                    loanId,
                    principalUsdc,
                    loan.dueAt
                ),
                lockId
            );
        }

        emit Financed(
            loanId,
            lockId,
            borrower,
            principalUsdc,
            loan.faceValueETH,
            loan.faceValueUSD,
            loan.dueAt,
            floorETH,
            ethUsd
        );
    }

    /// @notice Repay a loan from `msg.sender`. After a default the payment is
    ///         recorded as recovered USDC; before it, as repaid USDC.
    function repay(uint256 loanId, uint256 amountUsdc) external nonReentrant {
        _repay(loanId, msg.sender, amountUsdc);
    }

    /// @notice Repay a loan from a named payer (for example a buyer or a
    ///         recovery source). Owner-only; the payer must have approved this
    ///         bridge for the USDC amount.
    function repayFor(uint256 loanId, address payer, uint256 amountUsdc)
        external
        onlyOwner
        nonReentrant
    {
        if (payer == address(0)) revert ZeroAddress();
        _repay(loanId, payer, amountUsdc);
    }

    /// @notice Mark an unpaid, past-due loan as defaulted. A record only: this
    ///         contract moves no collateral and no ETH.
    function markDefault(uint256 loanId) external onlyOwner {
        Loan storage loan = _loans[loanId];
        if (loan.lockId == 0) revert LoanNotFound(loanId);
        if (loan.closed) revert LoanClosed(loanId);
        if (loan.defaulted) revert AlreadyDefaulted(loanId);
        if (block.timestamp <= loan.dueAt) revert NotDueYet(loan.dueAt);
        loan.defaulted = true;
        if (_isLifecycleVault()) {
            _report(
                abi.encodeWithSelector(IEWBLifecycleVaultBridgeView.recordDefault.selector, loan.lockId),
                loan.lockId
            );
        }
        emit Defaulted(loanId, loan.lockId, loan.outstandingUsdc);
    }

    /// @notice Close a defaulted loan when the collateral is to be taken under
    ///         the separate agreement, writing off the remaining USDC. Owner-only.
    function writeOff(uint256 loanId) external onlyOwner nonReentrant {
        Loan storage loan = _loans[loanId];
        if (loan.lockId == 0) revert LoanNotFound(loanId);
        if (loan.closed) revert LoanClosed(loanId);
        if (!loan.defaulted) revert NotDefaulted(loanId);
        uint256 remaining = loan.outstandingUsdc;
        loan.writtenOffUsdc += remaining;
        loan.outstandingUsdc = 0;
        loan.closed = true;
        outstandingByLock[loan.lockId] -= remaining;
        totalOutstandingUsdc -= remaining;
        totalWrittenOffUsdc += remaining;
        if (_isLifecycleVault()) {
            _report(
                abi.encodeWithSelector(
                    IEWBLifecycleVaultBridgeView.recordWriteOff.selector, loan.lockId, remaining
                ),
                loan.lockId
            );
            _report(
                abi.encodeWithSelector(IEWBLifecycleVaultBridgeView.resolveLock.selector, loan.lockId),
                loan.lockId
            );
        }
        emit WrittenOff(loanId, loan.lockId, remaining);
        emit LoanClosedEvent(loanId, loan.lockId);
    }

    // ── Guard for the vault's unlock and withdrawal ───────────────────────

    /// @notice Reverts while any USDC is outstanding on the lock. Call this
    ///         before unlocking the minting rights or withdrawing the lock.
    function beforeUnlock(uint256 lockId) external view {
        uint256 outstanding = outstandingByLock[lockId];
        if (outstanding != 0) revert DebtOutstanding();
    }

    /// @notice The same guard for a withdrawal or release of the lock.
    function beforeWithdraw(uint256 lockId) external view {
        uint256 outstanding = outstandingByLock[lockId];
        if (outstanding != 0) revert DebtOutstanding();
    }

    function canUnlock(uint256 lockId) external view returns (bool) {
        return outstandingByLock[lockId] == 0;
    }

    /// @notice The vault this bridge is wired to. The fresh vault's
    ///         `setCreditBridge` reads this and accepts the bridge only when it
    ///         points back at the vault.
    function whaleVault() external view returns (address) {
        return vault;
    }

    /// @notice The USDC still outstanding on a lock's open loan; zero when no
    ///         loan is open or the last one is closed.
    function outstandingDebt(uint256 lockId) external view returns (uint256) {
        return outstandingByLock[lockId];
    }

    /// @notice The credit deployed against a lock, in ETH wei: the lock's open
    ///         USDC loan converted at the oracle's ETH/USD price, rounded up.
    ///         Zero when the lock has no open loan. This is the vault-facing
    ///         `deployedForLock(lockId)` record.
    function deployedForLock(uint256 lockId) public view returns (uint256) {
        uint256 openLoanId = lastLoanByLock[lockId];
        if (openLoanId == 0) return 0;
        Loan storage loan = _loans[openLoanId];
        if (loan.closed || loan.outstandingUsdc == 0) return 0;
        if (oracle == address(0) || usdcDecimals == 0) revert NotConfigured();
        uint256 ethUsd = IEWBGorillaOracleBridgeView(oracle).getETHUSDPrice();
        if (ethUsd == 0) revert OraclePriceZero();
        uint256 numerator = loan.outstandingUsdc * 1e18 * 1e18;
        uint256 denominator = (uint256(10) ** usdcDecimals) * ethUsd;
        return (numerator + denominator - 1) / denominator;
    }

    /// @notice The minimum face value (ETH wei) that keeps the lock's open loan
    ///         within LTV, rounded up: `deployedForLock(lockId)` covered at the
    ///         owner's discretionary `ltvBps`. Zero when the lock has no open
    ///         loan. The LTV is locked while USDC is outstanding, so it cannot
    ///         move under an open loan.
    function requiredFaceETH(uint256 lockId) external view returns (uint256) {
        uint256 deployed = deployedForLock(lockId);
        if (deployed == 0) return 0;
        if (ltvBps == 0 || ltvBps > 10000) revert NotConfigured();
        return (deployed * 10000 + ltvBps - 1) / ltvBps;
    }

    /// @notice Vault callback when the vault records a lock. Only the wired
    ///         vault may call it. The bridge reads the vault's own lock record
    ///         and accepts it only when the lock is active, names tokens and
    ///         carries the same face it was told; it then records the notified
    ///         face and emits `VaultLockNotified`. A failure reverts the
    ///         vault's lock call, so a callback is never swallowed.
    function onLock(uint256 lockId, uint256 faceValueETH) external {
        if (msg.sender != vault) revert NotVault();
        if (vault == address(0)) revert NotConfigured();
        (uint256[] memory tokenIds, uint256 faceETH,, uint256 lockedAt,, bool active,) =
            IEWBWhaleVaultBridgeView(vault).getLock(lockId);
        if (lockedAt == 0) revert LockNotFound(lockId);
        if (!active) revert LockNotActive(lockId);
        if (tokenIds.length == 0) revert NoTokens(lockId);
        if (faceETH != faceValueETH) revert CallbackFaceMismatch(faceETH, faceValueETH);
        callbackFaceETH[lockId] = faceValueETH;
        emit VaultLockNotified(lockId, faceValueETH, faceETH);
    }

    /// @notice Vault callback when the vault unlocks a lock. Only the wired
    ///         vault may call it, and only while the vault still records the
    ///         lock as active and the bridge records no USDC outstanding on it.
    ///         It clears the notified face and emits `VaultUnlockNotified`.
    function onUnlock(uint256 lockId) external {
        if (msg.sender != vault) revert NotVault();
        if (vault == address(0)) revert NotConfigured();
        if (outstandingByLock[lockId] != 0) revert DebtOutstanding();
        (uint256[] memory tokenIds, uint256 faceETH,, uint256 lockedAt,, bool active,) =
            IEWBWhaleVaultBridgeView(vault).getLock(lockId);
        tokenIds;
        faceETH;
        if (lockedAt == 0) revert LockNotFound(lockId);
        if (!active) revert LockNotActive(lockId);
        callbackFaceETH[lockId] = 0;
        emit VaultUnlockNotified(lockId);
    }

    /// @notice The debt and repayment fields of one loan, as recorded.
    function loanSummary(uint256 loanId)
        external
        view
        returns (
            uint256 lockId,
            address borrower,
            uint256 principalUsdc,
            uint256 outstandingUsdc,
            uint256 repaidUsdc,
            uint256 recoveredUsdc,
            uint256 writtenOffUsdc
        )
    {
        Loan storage loan = _loans[loanId];
        return (
            loan.lockId,
            loan.borrower,
            loan.principalUsdc,
            loan.outstandingUsdc,
            loan.repaidUsdc,
            loan.recoveredUsdc,
            loan.writtenOffUsdc
        );
    }

    /// @notice The valuation, dates and status fields of one loan, as recorded.
    function loanTerms(uint256 loanId)
        external
        view
        returns (
            uint256 faceValueETH,
            uint256 faceValueUSD,
            uint256 fundedAt,
            uint256 dueAt,
            bool closed,
            bool defaulted
        )
    {
        Loan storage loan = _loans[loanId];
        return (
            loan.faceValueETH,
            loan.faceValueUSD,
            loan.fundedAt,
            loan.dueAt,
            loan.closed,
            loan.defaulted
        );
    }

    /// @notice The USDC amount this lock could be financed for at the current
    ///         configuration, derived from the lock's recorded ETH face and the
    ///         oracle's ETH/USD price. A view only; no USDC is moved.
    function maxCreditForLock(uint256 lockId) external view returns (uint256) {
        if (vault == address(0) || oracle == address(0) || usdcDecimals == 0) {
            revert NotConfigured();
        }
        uint256 faceETH;
        {
            uint256[] memory tokenIds;
            uint256 faceUSD;
            uint256 lockedAt;
            uint256 expiresAt;
            bool active;
            string memory purpose;
            (tokenIds, faceETH, faceUSD, lockedAt, expiresAt, active, purpose) =
                IEWBWhaleVaultBridgeView(vault).getLock(lockId);
            purpose;
            if (lockedAt == 0) revert LockNotFound(lockId);
            if (!active) revert LockNotActive(lockId);
            if (expiresAt != 0 && expiresAt <= block.timestamp) {
                revert LockExpired(lockId, expiresAt);
            }
            if (tokenIds.length == 0) revert NoTokens(lockId);
            if (faceETH == 0 || faceUSD == 0) revert ZeroFace(lockId);
        }
        uint256 ethUsd = IEWBGorillaOracleBridgeView(oracle).getETHUSDPrice();
        if (ethUsd == 0) revert OraclePriceZero();
        return _maxCreditUsdc(faceETH, ethUsd);
    }

    // ── Round loop: eight steps, read-only views and the reconcile step ──

    /// @notice Step 1 and 2 of the loop: the lock as the vault records it and
    ///         the oracle valuation the bridge enforces (LTV credit limit
    ///         included). Reverts with the bridge's own reason when the lock,
    ///         the vault or the oracle does not pass. A view only.
    function verifyLock(uint256 lockId)
        external
        view
        returns (
            uint256 faceETH,
            uint256 faceUSD,
            uint256 floorETH,
            uint256 ethUsd,
            uint256 maxCreditUsdc
        )
    {
        (faceETH, faceUSD, floorETH, ethUsd) = _value(lockId);
        maxCreditUsdc = _maxCreditUsdc(faceETH, ethUsd);
    }

    /// @notice Step 3: the facility's USDC balance at the funding address.
    function facilityUsdc() external view returns (uint256) {
        if (usdc == address(0) || fundingAddress == address(0)) revert NotConfigured();
        return IERC20BridgeView(usdc).balanceOf(fundingAddress);
    }

    /// @notice Step 8: whether this lock may open another round now: no USDC
    ///         outstanding on the lock, its last loan closed, and the lock and
    ///         oracle valuation still passing. A view only.
    function nextRoundAllowed(uint256 lockId) public view returns (bool) {
        if (outstandingByLock[lockId] != 0) return false;
        uint256 openLoanId = lastLoanByLock[lockId];
        if (openLoanId != 0 && !_loans[openLoanId].closed) return false;
        try this.verifyLock(lockId) returns (
            uint256 faceETH,
            uint256 faceUSD,
            uint256 floorETH,
            uint256 ethUsd,
            uint256 maxCreditUsdc
        ) {
            faceETH;
            faceUSD;
            floorETH;
            ethUsd;
            maxCreditUsdc;
            return true;
        } catch {
            return false;
        }
    }

    /// @notice One round's state as recorded: 0 None, 1 Open, 2 Reconciled.
    function roundState(uint256 roundId) external view returns (uint8) {
        Round storage round = _rounds[roundId];
        if (round.roundId == 0) revert RoundNotFound(roundId);
        return uint8(round.state);
    }

    /// @notice Step 7: reconcile a closed round's USDC and outstanding debt.
    ///         Owner-only. Refused while any USDC is outstanding on the round's
    ///         loan or on its lock. The facility balance and the total
    ///         outstanding USDC are recorded on the round as read at this block.
    ///         A round opened again by `finance` is reconciled there first, so
    ///         no round can be skipped.
    function reconcileRound(uint256 roundId) external onlyOwner {
        Round storage round = _rounds[roundId];
        if (round.roundId == 0) revert RoundNotFound(roundId);
        if (round.state == RoundState.Reconciled) revert RoundAlreadyReconciled(roundId);
        Loan storage loan = _loans[round.loanId];
        if (!loan.closed || loan.outstandingUsdc != 0) {
            revert RoundNotClosed(roundId, loan.outstandingUsdc);
        }
        if (outstandingByLock[round.lockId] != 0) {
            revert RoundDebtOutstanding(round.lockId, outstandingByLock[round.lockId]);
        }
        _markReconciled(round);
    }

    /// @notice The eight round steps for one round, each true only when its
    ///         on-chain condition holds: 1 lock verified, 2 oracle valuation
    ///         verified, 3 facility USDC confirmed, 4 USDC released, 5 borrower
    ///         obligation recorded, 6 repayment received, 7 reconciled, 8 next
    ///         round permitted.
    function roundProgress(uint256 roundId) external view returns (bool[8] memory steps) {
        Round storage round = _rounds[roundId];
        if (round.roundId == 0) revert RoundNotFound(roundId);
        Loan storage loan = _loans[round.loanId];
        steps[0] = round.faceValueETH != 0 && round.faceValueUSD != 0;
        steps[1] = round.floorETH != 0 && round.ethUsd != 0 && round.maxCreditUsdc != 0;
        steps[2] =
            round.principalUsdc != 0 && round.facilityUsdcBefore >= round.principalUsdc;
        steps[3] = loan.fundedAt != 0 && loan.principalUsdc == round.principalUsdc;
        steps[4] = round.borrower != address(0) && loan.borrower == round.borrower;
        steps[5] = loan.closed || loan.repaidUsdc != 0 || loan.recoveredUsdc != 0;
        steps[6] = round.state == RoundState.Reconciled;
        steps[7] = nextRoundAllowed(round.lockId);
    }

    /// @notice One round: identity, principal, open time and state.
    function getRound(uint256 roundId)
        external
        view
        returns (
            uint256 lockId,
            uint256 loanId,
            address borrower,
            uint256 principalUsdc,
            uint256 openedAt,
            uint8 state
        )
    {
        Round storage round = _rounds[roundId];
        if (round.roundId == 0) revert RoundNotFound(roundId);
        return (
            round.lockId,
            round.loanId,
            round.borrower,
            round.principalUsdc,
            round.openedAt,
            uint8(round.state)
        );
    }

    /// @notice One round's recorded valuation and the facility USDC balance read
    ///         before the USDC release.
    function getRoundValuation(uint256 roundId)
        external
        view
        returns (
            uint256 faceValueETH,
            uint256 faceValueUSD,
            uint256 floorETH,
            uint256 ethUsd,
            uint256 maxCreditUsdc,
            uint256 facilityUsdcBefore
        )
    {
        Round storage round = _rounds[roundId];
        if (round.roundId == 0) revert RoundNotFound(roundId);
        return (
            round.faceValueETH,
            round.faceValueUSD,
            round.floorETH,
            round.ethUsd,
            round.maxCreditUsdc,
            round.facilityUsdcBefore
        );
    }

    /// @notice One round's reconciliation record.
    function getRoundReconciliation(uint256 roundId)
        external
        view
        returns (
            uint256 reconciledAt,
            uint256 facilityUsdcAtReconcile,
            uint256 totalOutstandingAtReconcile
        )
    {
        Round storage round = _rounds[roundId];
        if (round.roundId == 0) revert RoundNotFound(roundId);
        return (
            round.reconciledAt,
            round.facilityUsdcAtReconcile,
            round.totalOutstandingAtReconcile
        );
    }

    // ── Internals ────────────────────────────────────────────────────────

    function _requireConfigured() private view {
        if (
            vault == address(0) || oracle == address(0) || usdc == address(0)
                || fundingAddress == address(0)
        ) revert NotConfigured();
        if (
            ltvBps == 0 || ltvBps > 10000 || maxPerLockUsdc == 0 || termSeconds == 0
                || usdcDecimals == 0 || usdcDecimals > 24
        ) revert NotConfigured();
    }

    /// @dev Mandatory deed gate: no draw without a bound, currently enforced
    ///      deed on this bridge's own vault. Fail closed on every branch.
    function _requireDeed() private view {
        address authority = deedAuthority;
        if (authority == address(0) || authority.code.length == 0) revert DeedAuthorityNotSet();
        IDeedAuthorityGate gate = IDeedAuthorityGate(authority);
        address deedVault = gate.vault();
        if (deedVault != vault) revert DeedVaultMismatch(deedVault);
        if (gate.deedHash() == bytes32(0)) revert DeedNotEnforced();
        if (!gate.enforced(block.timestamp)) revert DeedNotEnforced();
    }

    function _value(uint256 lockId)
        private
        view
        returns (uint256 faceETH, uint256 faceUSD, uint256 floorETH, uint256 ethUsd)
    {
        uint256[] memory tokenIds;
        {
            uint256 lockedAt;
            uint256 expiresAt;
            bool active;
            string memory purpose;
            (tokenIds, faceETH, faceUSD, lockedAt, expiresAt, active, purpose) =
                IEWBWhaleVaultBridgeView(vault).getLock(lockId);
            purpose;
            if (lockedAt == 0) revert LockNotFound(lockId);
            if (!active) revert LockNotActive(lockId);
            if (expiresAt != 0 && expiresAt <= block.timestamp) {
                revert LockExpired(lockId, expiresAt);
            }
        }
        if (tokenIds.length == 0) revert NoTokens(lockId);
        if (faceETH == 0 || faceUSD == 0) revert ZeroFace(lockId);

        {
            address vaultOracle = IEWBWhaleVaultBridgeView(vault).oracle();
            if (vaultOracle != oracle) revert VaultOracleMismatch(vaultOracle, oracle);
        }

        if (_isTieredOracle()) {
            floorETH = _tieredFloor(tokenIds);
        } else {
            floorETH = _legacyFloor(faceETH, tokenIds.length);
        }
        ethUsd = IEWBGorillaOracleBridgeView(oracle).getETHUSDPrice();
        if (ethUsd == 0) revert OraclePriceZero();
    }

    /// @dev True when the wired oracle answers `TIER_COUNT()`: the fresh
    ///      per-tier oracle. The old single-floor oracle does not.
    function _isTieredOracle() private view returns (bool) {
        (bool ok, bytes memory data) =
            oracle.staticcall(abi.encodeWithSelector(IEWBTieredOracleBridgeView.TIER_COUNT.selector));
        return ok && data.length >= 32 && abi.decode(data, (uint256)) > 0;
    }

    /// @dev Fresh tiered oracle path: each token's assigned tier is read from
    ///      the vault, that tier's floor is read from the fresh oracle, and
    ///      each token's face is checked against its own tier floor (±5% of
    ///      the face). A stale or missing floor reverts with the oracle's own
    ///      reason (`Unavailable()`), never zero. Returns the average floor
    ///      for the event only.
    function _tieredFloor(uint256[] memory tokenIds) private view returns (uint256 floorETH) {
        uint256 n = tokenIds.length;
        uint256[] memory one = new uint256[](1);
        uint256 sumFloor;
        for (uint256 i = 0; i < n; i++) {
            one[0] = tokenIds[i];
            sumFloor += _tieredTokenFloor(tokenIds[i], one);
        }
        floorETH = sumFloor / n;
    }

    function _tieredTokenFloor(uint256 tokenId, uint256[] memory one)
        private
        view
        returns (uint256 tierFloor)
    {
        (uint8 tier, bool assigned) = IEWBWhaleVaultBridgeView(vault).tokenTiers(tokenId);
        if (!assigned) revert TierNotAssigned(tokenId);
        if (tier >= 4) revert InvalidTier(tier);

        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBTieredOracleBridgeView.getTierFloorETH.selector, tier)
        );
        if (!ok) {
            if (data.length == 0) revert OracleFloorZero();
            assembly {
                revert(add(data, 32), mload(data))
            }
        }
        tierFloor = abi.decode(data, (uint256));
        if (tierFloor == 0) revert OracleFloorZero();

        (uint256 tokenFace,) = IEWBWhaleVaultBridgeView(vault).calculateFaceValue(one);
        if (tokenFace == 0) revert ZeroFace(tokenId);
        uint256 diff = tokenFace > tierFloor ? tokenFace - tierFloor : tierFloor - tokenFace;
        if (diff * 10000 > tokenFace * maxDeviationBps) {
            revert PriceDeviation(tokenFace, tierFloor, maxDeviationBps);
        }
    }

    /// @dev Legacy single-floor oracle path, unchanged: one batch average
    ///      face within the oracle's ±5% floor deviation, with the old
    ///      manual-floor freshness read.
    function _legacyFloor(uint256 faceETH, uint256 tokenCount)
        private
        view
        returns (uint256 floorETH)
    {
        floorETH = IEWBGorillaOracleBridgeView(oracle).getFloorPriceETH();
        if (floorETH == 0) revert OracleFloorZero();

        if (IEWBGorillaOracleBridgeView(oracle).useManualFloor()) {
            uint256 setAt = IEWBGorillaOracleBridgeView(oracle).manualFloorSetAt();
            uint256 maxAge = IEWBGorillaOracleBridgeView(oracle).manualFloorMaxAge();
            if (
                setAt == 0 || maxAge == 0 || block.timestamp < setAt
                    || block.timestamp - setAt > maxAge
            ) revert OracleFloorStale(setAt, maxAge);
        }

        uint256 perTokenFaceETH = faceETH / tokenCount;
        uint256 diff = perTokenFaceETH > floorETH
            ? perTokenFaceETH - floorETH
            : floorETH - perTokenFaceETH;
        if (diff * 10000 > floorETH * maxDeviationBps) {
            revert PriceDeviation(perTokenFaceETH, floorETH, maxDeviationBps);
        }
    }

    /// @dev The payment part of `finance`, kept separate to keep the stack
    ///      shallow: every check runs before any USDC leaves the funding address.
    function _draw(uint256 lockId, address borrower, uint256 principalUsdc)
        private
        returns (uint256 faceETH, uint256 faceUSD, uint256 floorETH, uint256 ethUsd)
    {
        (faceETH, faceUSD, floorETH, ethUsd) = _value(lockId);

        {
            uint256 maxCreditUsdc = _maxCreditUsdc(faceETH, ethUsd);
            if (principalUsdc > maxCreditUsdc) revert AboveLtv(principalUsdc, maxCreditUsdc);
        }
        if (principalUsdc > maxPerLockUsdc) {
            revert AbovePerLockCap(principalUsdc, maxPerLockUsdc);
        }

        {
            uint256 facilityBalance = IERC20BridgeView(usdc).balanceOf(fundingAddress);
            if (facilityBalance < principalUsdc) {
                revert InsufficientFacilityUsdc(principalUsdc, facilityBalance);
            }
        }

        {
            uint256 beforeBorrower = IERC20BridgeView(usdc).balanceOf(borrower);
            if (!IERC20BridgeView(usdc).transferFrom(fundingAddress, borrower, principalUsdc)) {
                revert UsdcTransferFailed();
            }
            uint256 afterBorrower = IERC20BridgeView(usdc).balanceOf(borrower);
            if (afterBorrower != beforeBorrower + principalUsdc) {
                revert UsdcTransferMismatch(beforeBorrower, afterBorrower, principalUsdc);
            }
        }
    }

    /// @dev USD is taken at 18 decimals from ETH wei and the oracle's 18-decimal
    ///      ETH/USD price, then converted to USDC base units at usdcDecimals.
    function _maxCreditUsdc(uint256 faceETH, uint256 ethUsd)
        private
        view
        returns (uint256)
    {
        uint256 usd18 = (faceETH * ethUsd) / 1e18;
        return (usd18 * ltvBps * (uint256(10) ** usdcDecimals)) / (10000 * 1e18);
    }

    function _repay(uint256 loanId, address payer, uint256 amountUsdc) private {
        Loan storage loan = _loans[loanId];
        if (loan.lockId == 0) revert LoanNotFound(loanId);
        if (loan.closed) revert LoanClosed(loanId);
        if (amountUsdc == 0) revert ZeroRepay();
        if (amountUsdc > loan.outstandingUsdc) {
            revert AboveOutstanding(amountUsdc, loan.outstandingUsdc);
        }

        uint256 beforeFunding = IERC20BridgeView(usdc).balanceOf(fundingAddress);
        if (!IERC20BridgeView(usdc).transferFrom(payer, fundingAddress, amountUsdc)) {
            revert UsdcTransferFailed();
        }
        uint256 afterFunding = IERC20BridgeView(usdc).balanceOf(fundingAddress);
        if (afterFunding != beforeFunding + amountUsdc) {
            revert UsdcTransferMismatch(beforeFunding, afterFunding, amountUsdc);
        }

        bool recovered = loan.defaulted;
        uint256 beforeOutstanding = loan.outstandingUsdc;
        if (recovered) loan.recoveredUsdc += amountUsdc;
        else loan.repaidUsdc += amountUsdc;
        loan.outstandingUsdc -= amountUsdc;
        outstandingByLock[loan.lockId] -= amountUsdc;
        totalOutstandingUsdc -= amountUsdc;
        if (recovered) totalRecoveredUsdc += amountUsdc;
        else totalRepaidUsdc += amountUsdc;

        if (_isLifecycleVault()) {
            if (recovered) {
                bytes32 recoveryRef = keccak256(abi.encode(loanId, beforeOutstanding, amountUsdc));
                _report(
                    abi.encodeWithSelector(
                        IEWBLifecycleVaultBridgeView.recordRecovery.selector,
                        loan.lockId,
                        amountUsdc,
                        recoveryRef
                    ),
                    loan.lockId
                );
            } else {
                _report(
                    abi.encodeWithSelector(
                        IEWBLifecycleVaultBridgeView.reportRepayment.selector,
                        loan.lockId,
                        amountUsdc
                    ),
                    loan.lockId
                );
            }
        }

        emit Repaid(loanId, loan.lockId, payer, amountUsdc, loan.outstandingUsdc, recovered);

        if (loan.outstandingUsdc == 0) {
            loan.closed = true;
            emit LoanClosedEvent(loanId, loan.lockId);
        }
    }

    /// @dev True when the wired vault answers `LOCK_TERM()`: the lifecycle
    ///      vault, to which this bridge reports every loan event.
    function _isLifecycleVault() private view returns (bool) {
        (bool ok, bytes memory data) = vault.staticcall(
            abi.encodeWithSelector(IEWBLifecycleVaultBridgeView.LOCK_TERM.selector)
        );
        return ok && data.length >= 32 && abi.decode(data, (uint256)) > 0;
    }

    /// @dev Step 7/8 gate: reconcile the lock's previous round before another
    ///      round opens, and refuse while that round still carries debt.
    function _reconcilePreviousRound(uint256 lockId) private {
        uint256 roundId = lastRoundByLock[lockId];
        if (roundId == 0) return;
        Round storage round = _rounds[roundId];
        if (round.state == RoundState.Reconciled) return;
        Loan storage loan = _loans[round.loanId];
        if (!loan.closed || loan.outstandingUsdc != 0) {
            revert RoundDebtOutstanding(lockId, loan.outstandingUsdc);
        }
        if (outstandingByLock[lockId] != 0) {
            revert RoundDebtOutstanding(lockId, outstandingByLock[lockId]);
        }
        _markReconciled(round);
    }

    /// @dev Record the reconciliation of one closed round at this block: the
    ///      facility's USDC balance and the total USDC outstanding are read and
    ///      stored, and the round becomes Reconciled.
    function _markReconciled(Round storage round) private {
        round.state = RoundState.Reconciled;
        round.reconciledAt = block.timestamp;
        round.facilityUsdcAtReconcile = IERC20BridgeView(usdc).balanceOf(fundingAddress);
        round.totalOutstandingAtReconcile = totalOutstandingUsdc;
        emit RoundReconciled(
            round.roundId,
            round.lockId,
            round.facilityUsdcAtReconcile,
            round.totalOutstandingAtReconcile
        );
    }

    /// @dev Report to the lifecycle vault and revert if it refuses, so the
    ///      vault's state is always the vault's own and never assumed.
    function _report(bytes memory callData, uint256 lockId) private {
        (bool ok,) = vault.call(callData);
        if (!ok) revert VaultReportFailed(lockId);
    }
}
