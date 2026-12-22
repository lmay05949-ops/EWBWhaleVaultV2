// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @dev The one bridge function the vault calls in `bindAndFinance`.
interface IEWBCreditBridgeFinance {
    function finance(uint256 lockId, address borrower, uint256 principalUsdc)
        external
        returns (uint256 loanId);
}

/// @title EWBWhaleVaultLifecycle
/// @notice The updated three-right vault: the vault is the final authority on
///         collateral release, and the credit bridge reports loan status to it.
///         Not deployed, not audited, source and tests only.
///
/// @dev The lifecycle is explicit on chain (the `State` enum):
///      1. Reserved   — a right exists with a tier and face, no token ID yet.
///      2. Bound      — the actual NFT, its ERC-6551 account, the account's
///                      own native ETH and the oracle floor are verified; the
///                      730-day clock starts (expiresAt = boundAt + LOCK_TERM).
///                      A bound right that is never borrowed unlocks after
///                      those 730 days with no debt and its ETH in place.
///      3. Financed   — the bridge reported a loan; dueAt <= expiresAt.
///      4. Repaid     — principal fully repaid (no write-off counted as
///                      repayment); unlock only once the term has elapsed.
///         Defaulted  — overdue and unpaid, recorded only by the bridge's
///                      `markDefault`; or Resolved after debt resolved.
///      5. Unlocked   — only after the term AND debt resolved; a Bound
///                      right reaches it with no loan at all.
///
///      Accounting is kept apart and never inferred: principalUsdc, accruedUsdc,
///      repaidUsdc, recoveredUsdc, writtenOffUsdc, excessUsdc and claimUsdc
///      (= principal + accrued − repaid − recovered − writtenOff). A repayment
///      after default is recorded as a recovery, not as a repayment; a
///      write-off never sets Repaid and never releases collateral; recovery
///      above the claim is recorded as excessUsdc under an explicit rule.
///      Every recovery carries a unique reference (replay-protected).
///
///      Roles: OWNER (operational: reserve, bind, config, tier, unlock,
///      pause/unpause and guardian) — the agreed administrator constant;
///      guardian (emergency: recovery, write-off, resolve, extend, pause and
///      the lien claim), initialised to the same administrator and changeable
///      only by the owner with an event, so no new privileged address is
///      assumed. Default is recorded only by the wired bridge (the owner's
///      `markDefault` on the bridge) — the guardian cannot record a default.
///      The bridge may report its own loan events only through the wired
///      `creditBridge` (whose `whaleVault()` must point back here).
///
///      Pause stops only new risk (reserve, bind, new financing); every
///      protection remains: repayment, default, recovery, write-off, resolve,
///      extend and unlock still work while paused. No function bypasses the
///      debt or lock checks.
///
///      ERC-6551 boundary: the lock is tied to the token ID, not to a holder.
///      A transfer of the NFT does not erase or reset the lock and cannot
///      release collateral; it only changes who controls the token-bound
///      account. At binding the account's native ETH is checked (its own, not
///      pooled); the account implementation's lien keeps that ETH in place
///      while a debt stands. The vault releases the lien only while no
///      secured obligation remains — Bound (never borrowed), Repaid or
///      Resolved — and refuses while Financed or Defaulted, so the owner
///      cannot clear the lender's lien early. On unlock the account's lien
///      must already be released (LienStillSet otherwise); after Bound or
///      Repaid the account must still hold its own ETH (BackingMoved
///      otherwise). No token is wrapped, held or read by this vault.
interface IEWBFloorOracleTieredLifecycle {
    function getTierFloorETH(uint8 tier) external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
}

interface IERC721OwnerOfLifecycle {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IERC6551RegistryLifecycle {
    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external view returns (address);
}

interface IERC6551AccountLifecycle {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

interface IAccountLienLifecycle {
    function lienController() external view returns (address);
    function lienETH() external view returns (uint128);
    function releaseLien() external;
    function claimLien(address to, uint256 value, bytes calldata data)
        external
        returns (bytes memory);
}

interface IEWBCreditBridgeLifecycle {
    function whaleVault() external view returns (address);
    function onLock(uint256 lockId, uint256 faceValueETH) external;
    function onUnlock(uint256 lockId) external;
    function outstandingDebt(uint256 lockId) external view returns (uint256);
}

contract EWBWhaleVaultLifecycle {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    uint256 public constant CHAIN_ID = 1;
    bytes32 public constant ACCOUNT_SALT = bytes32(0);

    uint8 public constant TIER_EPIC_ID = 0;
    uint8 public constant TIER_SUPER_RARE_ID = 1;
    uint8 public constant TIER_RARE_ID = 2;
    uint8 public constant TIER_STANDARD_ID = 3;
    uint8 public constant TIER_COUNT = 4;

    uint256 public constant EPIC_FACE_ETH = 315 ether;
    uint256 public constant SUPER_RARE_FACE_ETH = 22 ether;
    uint256 public constant RARE_FACE_ETH = 10 ether;
    uint256 public constant STANDARD_FACE_ETH = 1 ether;

    uint256 public constant EXCLUDED_TOKEN_ID_A = 636;
    uint256 public constant EXCLUDED_TOKEN_ID_B = 640;

    uint256 public constant TOTAL_CREDIT_ETH = 6391 ether;
    uint256 public constant MAX_LOCK_FACE_ETH = 700 ether;
    uint256 public constant SNAPSHOT_MAX_DEV_BPS = 500;

    /// @notice The 730-day rule: expiresAt = boundAt + LOCK_TERM at binding.
    uint256 public constant LOCK_TERM = 730 days;
    /// @notice Hard cap for an approved extension of a financed loan: the
    ///         total may not go beyond boundAt + MAX_LOCK_TERM (1,095 days),
    ///         which leaves 365 days of extension room after a 730-day term.
    uint256 public constant MAX_LOCK_TERM = 1095 days;

    enum State {
        None,
        Reserved,
        Bound,
        Financed,
        Repaid,
        Defaulted,
        Resolved,
        Unlocked
    }

    struct TierAssignment {
        uint8 tier;
        bool assigned;
    }

    struct Lock {
        uint256[] tokenIds;
        uint8 tier;
        State state;
        address account;
        uint256 faceValueETH;
        uint256 faceValueUSD;
        uint256 reservedAt;
        uint256 boundAt;
        uint256 expiresAt;
        uint256 loanId;
        uint256 dueAt;
        uint256 principalUsdc;
        uint256 accruedUsdc;
        uint256 repaidUsdc;
        uint256 recoveredUsdc;
        uint256 writtenOffUsdc;
        uint256 excessUsdc;
        uint256 claimUsdc;
        string purpose;
    }

    address public immutable oracle;
    address public immutable accountImplementation;
    address public creditBridge;
    address public guardian;
    bool public paused;
    bool public tiersLocked;
    uint256 public lockCount;
    uint256 public totalLockedFaceETH;

    mapping(uint256 => TierAssignment) public tokenTiers;
    mapping(uint256 => bool) public tokenIdLocked;
    mapping(uint256 => uint256) public tokenIdToLockId;
    mapping(uint256 => address) public tokenAccount;
    mapping(bytes32 => bool) public recoveryRefs;
    mapping(uint256 => Lock) private _locks;
    bool private _entered;

    event RightReserved(uint256 indexed lockId, uint8 tier, uint256 faceValueETH, uint256 expiresAt);
    event RightBound(uint256 indexed lockId, uint256 indexed tokenId, address account);
    event MintingRightsLocked(
        uint256 indexed lockId,
        uint256[] tokenIds,
        uint256 faceValueETH,
        uint256 faceValueUSD,
        string purpose,
        uint256 expiresAt
    );
    event LockStateChanged(uint256 indexed lockId, uint8 oldState, uint8 newState);
    event LockFinanced(uint256 indexed lockId, uint256 loanId, uint256 principalUsdc, uint256 dueAt);
    event AccrualRecorded(uint256 indexed lockId, uint256 amountUsdc, uint256 claimUsdc);
    event PaymentRecorded(
        uint256 indexed lockId,
        uint256 amountUsdc,
        uint256 repaidUsdc,
        uint256 claimUsdc
    );
    event DefaultRecorded(uint256 indexed lockId, uint256 dueAt, uint256 claimUsdc);
    event RecoveryRecorded(
        uint256 indexed lockId,
        uint256 amountUsdc,
        bytes32 recoveryRef,
        uint256 recoveredUsdc,
        uint256 claimUsdc
    );
    event ExcessRecovery(uint256 indexed lockId, uint256 excessUsdc);
    event WriteOffRecorded(
        uint256 indexed lockId,
        uint256 amountUsdc,
        uint256 writtenOffUsdc,
        uint256 claimUsdc
    );
    event LockResolved(uint256 indexed lockId);
    event AccountLienReleased(uint256 indexed lockId);
    event AccountLienClaimed(uint256 indexed lockId, address to, uint256 value);
    event LoanExtended(uint256 indexed lockId, uint256 oldDueAt, uint256 newDueAt);
    event LockExpiryExtended(uint256 indexed lockId, uint256 oldExpiresAt, uint256 newExpiresAt);
    event MintingRightsUnlocked(uint256 indexed lockId);
    event GuardianSet(address indexed previousGuardian, address indexed newGuardian);
    event CreditBridgeSet(address bridge);
    event PausedStateChanged(bool paused, address by);
    event TiersLocked();

    error NotOwner();
    error NotGuardian();
    error NotBridge();
    error InvalidAddress();
    error ContractPaused();
    error Reentrant();
    error InvalidTierParam(uint8 tier);
    error InvalidTier(uint256 tokenId, uint8 tier);
    error LengthMismatch();
    error NoTokens();
    error DuplicateTokenId(uint256 tokenId);
    error ExcludedTokenId(uint256 tokenId);
    error TierNotAssigned(uint256 tokenId);
    error TierMismatch(uint256 tokenId, uint8 assigned, uint8 expected);
    error TokenNotMinted(uint256 tokenId);
    error TokenNotOwnedByVaultOwner(uint256 tokenId, address holder);
    error TokenIdAlreadyLocked(uint256 tokenId);
    error TiersAlreadyLocked();
    error LockAlreadyBound(uint256 lockId);
    error EmptyPurpose();
    error ExpiryInPast();
    error ZeroFace();
    error ZeroAmount();
    error AboveLockMax(uint256 faceETH, uint256 maxFaceETH);
    error TotalCreditExceeded(uint256 total, uint256 cap);
    error AccountImplementationNotDeployed(address implementation);
    error AccountNotDeployed(address account);
    error AccountNotBound(address account, uint256 tokenId);
    error LockNotFound(uint256 lockId);
    error LockNotInState(uint256 lockId, uint8 state);
    error LoanOutlivesCollateral(uint256 dueAt, uint256 expiresAt);
    error LoanDueInPast(uint256 dueAt);
    error InvalidDueAt(uint256 dueAt);
    error AboveMaxTerm(uint256 requested, uint256 maxDueAt);
    error NotOverdue(uint256 dueAt);
    error ClaimOutstanding(uint256 claimUsdc);
    error AboveClaim(uint256 amountUsdc, uint256 claimUsdc);
    error DuplicateRecoveryRef(bytes32 recoveryRef);
    error LienStillSet();
    error LienNotSet();
    error BackingMoved(uint256 balanceETH, uint256 requiredETH);
    error LockNotElapsed(uint256 expiresAt);
    error DebtOutstanding(uint256 lockId, uint256 debt);
    error CreditBridgeAlreadySet(address bridge);
    error CreditBridgeNotContract(address bridge);
    error CreditBridgeVaultMismatch(address pointed, address expected);
    error CreditBridgeCallFailed(uint256 lockId, string reason);
    error CreditBridgeUnavailable(uint256 lockId);
    error FaceBelowRequirement(uint256 faceETH, uint256 requiredETH);
    error PriceDeviation(uint256 faceETH, uint256 floorETH, uint256 maxDeviationBps);
    error FloorUnavailable(uint8 tier);
    error PriceUnavailable();
    error OracleCallFailed();
    error UnauthorisedRecipient(address to);
    error AboveLien(uint256 value, uint256 lienETH);
    error AboveObligation(uint256 valueETH, uint256 maxETH);

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    modifier onlyOwnerOrGuardian() {
        if (msg.sender != OWNER && msg.sender != guardian) revert NotGuardian();
        _;
    }

    modifier onlyGuardianOrBridge() {
        if (msg.sender != guardian && msg.sender != creditBridge) revert NotGuardian();
        _;
    }

    modifier onlyBridge() {
        if (creditBridge == address(0) || msg.sender != creditBridge) revert NotBridge();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert ContractPaused();
        _;
    }

    modifier nonReentrant() {
        if (_entered) revert Reentrant();
        _entered = true;
        _;
        _entered = false;
    }

    constructor(address oracle_, address accountImplementation_) {
        if (oracle_ == address(0) || oracle_.code.length == 0) revert InvalidAddress();
        if (accountImplementation_.code.length == 0) {
            revert AccountImplementationNotDeployed(accountImplementation_);
        }
        oracle = oracle_;
        accountImplementation = accountImplementation_;
        guardian = OWNER;
    }

    // ── Roles, pause and wiring ────────────────────────────────────────

    /// @notice Appoint the emergency guardian. Owner-only, never zero; starts
    ///         as the agreed administrator, so no other privileged address is
    ///         assumed until the owner appoints one.
    function setGuardian(address newGuardian) external onlyOwner {
        if (newGuardian == address(0)) revert InvalidAddress();
        emit GuardianSet(guardian, newGuardian);
        guardian = newGuardian;
    }

    /// @notice Pause new risk (reserve, bind, new financing) only. Existing
    ///         debt and collateral protections (repayment, default, recovery,
    ///         write-off, resolve, extension, unlock) remain available.
    function pause() external onlyOwnerOrGuardian {
        paused = true;
        emit PausedStateChanged(true, msg.sender);
    }

    function unpause() external onlyOwner {
        paused = false;
        emit PausedStateChanged(false, msg.sender);
    }

    /// @notice Wire the credit bridge once; it must be a contract whose
    ///         `whaleVault()` points back at this vault.
    function setCreditBridge(address bridge_) external onlyOwner {
        if (bridge_ == address(0) || bridge_.code.length == 0) {
            revert CreditBridgeNotContract(bridge_);
        }
        if (creditBridge != address(0)) revert CreditBridgeAlreadySet(creditBridge);
        (bool ok, bytes memory data) =
            bridge_.staticcall(abi.encodeWithSelector(IEWBCreditBridgeLifecycle.whaleVault.selector));
        if (!ok || data.length < 32) revert CreditBridgeUnavailable(0);
        address pointed = abi.decode(data, (address));
        if (pointed != address(this)) revert CreditBridgeVaultMismatch(pointed, address(this));
        creditBridge = bridge_;
        emit CreditBridgeSet(bridge_);
    }

    // ── Tiers ─────────────────────────────────────────────────────────

    function setTokenTiers(uint256[] calldata tokenIds, uint8[] calldata tiers)
        external
        onlyOwner
    {
        if (tiersLocked) revert TiersAlreadyLocked();
        uint256 n = tokenIds.length;
        if (n == 0 || n != tiers.length) revert LengthMismatch();
        for (uint256 i = 0; i < n; i++) {
            uint256 id = tokenIds[i];
            if (id == EXCLUDED_TOKEN_ID_A || id == EXCLUDED_TOKEN_ID_B) {
                revert ExcludedTokenId(id);
            }
            if (tiers[i] >= TIER_COUNT) revert InvalidTier(id, tiers[i]);
            for (uint256 j = 0; j < i; j++) {
                if (tokenIds[j] == id) revert DuplicateTokenId(id);
            }
            tokenTiers[id] = TierAssignment({tier: tiers[i], assigned: true});
        }
    }

    function lockTiers() external onlyOwner {
        if (tiersLocked) revert TiersAlreadyLocked();
        tiersLocked = true;
        emit TiersLocked();
    }

    // ── Lifecycle: Reserved → Bound ───────────────────────────────────

    /// @notice Reserve one right before its token is bound: tier, face,
    ///         purpose and reservation expiry, with no token ID. A reservation
    ///         is not a token-level lock (`isMintingRightLocked` stays false).
    function reserveRight(uint8 tier, string calldata purpose, uint256 expiresAt)
        external
        onlyOwner
        whenNotPaused
        returns (uint256 lockId)
    {
        if (tier >= TIER_COUNT) revert InvalidTierParam(tier);
        if (bytes(purpose).length == 0) revert EmptyPurpose();
        if (expiresAt != 0 && expiresAt <= block.timestamp) revert ExpiryInPast();

        uint256 faceETH = _tierFaceETH(tier);
        _checkFace(tier, faceETH);
        uint256 nextTotal = totalLockedFaceETH + faceETH;
        if (nextTotal > TOTAL_CREDIT_ETH) revert TotalCreditExceeded(nextTotal, TOTAL_CREDIT_ETH);
        uint256 faceUSD = (faceETH * _ethUsd()) / 1e18;

        lockId = ++lockCount;
        Lock storage lock = _locks[lockId];
        lock.tier = tier;
        lock.state = State.Reserved;
        lock.faceValueETH = faceETH;
        lock.faceValueUSD = faceUSD;
        lock.reservedAt = block.timestamp;
        lock.expiresAt = expiresAt;
        lock.purpose = purpose;
        totalLockedFaceETH = nextTotal;

        emit RightReserved(lockId, tier, faceETH, expiresAt);
        emit LockStateChanged(lockId, uint8(State.None), uint8(State.Reserved));
    }

    /// @notice Bind a reserved right to its actual token ID: the NFT must be
    ///         held by the administrator wallet, its tier must match the
    ///         reservation, the oracle floor must be fresh, its canonical
    ///         ERC-6551 account must exist and be bound to this token, and
    ///         that account must hold its own native ETH for the face. The 730-day
    ///         clock starts here: expiresAt = boundAt + LOCK_TERM.
    function bindRight(uint256 lockId, uint256 tokenId)
        external
        onlyOwner
        nonReentrant
        whenNotPaused
    {
        _bind(lockId, tokenId);
    }

    /// @notice Bind a reserved right to its actual token ID and finance it in
    ///         the same transaction. The vault is the only caller the bridge
    ///         accepts for `finance` besides the owner, so the bind and the
    ///         loan succeed or revert together: a failing finance (oracle,
    ///         deviation, LTV, per-lock cap, funding address) leaves the right
    ///         Reserved with no token bound. Owner-only and paused like
    ///         `bindRight`; the bridge's own checks are unchanged.
    function bindAndFinance(
        uint256 lockId,
        uint256 tokenId,
        address borrower,
        uint256 principalUsdc
    ) external onlyOwner nonReentrant whenNotPaused {
        _bind(lockId, tokenId);
        address bridge = creditBridge;
        if (bridge == address(0)) revert CreditBridgeUnavailable(lockId);
        IEWBCreditBridgeFinance(bridge).finance(lockId, borrower, principalUsdc);
    }

    function _bind(uint256 lockId, uint256 tokenId) private {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Reserved) revert LockNotInState(lockId, uint8(lock.state));
        if (lock.expiresAt != 0 && block.timestamp > lock.expiresAt) revert ExpiryInPast();
        if (tokenId == EXCLUDED_TOKEN_ID_A || tokenId == EXCLUDED_TOKEN_ID_B) {
            revert ExcludedTokenId(tokenId);
        }
        if (tokenIdLocked[tokenId]) revert TokenIdAlreadyLocked(tokenId);
        _checkTokenForReservation(lockId, tokenId);

        address account = _requireBoundAccount(tokenId);
        uint256 face = lock.faceValueETH;
        uint256 backing = account.balance;
        if (backing < face) revert BackingMoved(backing, face);
        if (IAccountLienLifecycle(account).lienController() != address(this)
            || uint256(IAccountLienLifecycle(account).lienETH()) < face) {
            revert LienNotSet();
        }

        _recordBound(lockId, tokenId, account);
        _emitBound(lockId, tokenId, account, face);
        _onLock(lockId, face);
    }

    function _checkTokenForReservation(uint256 lockId, uint256 tokenId) private view {
        Lock storage lock = _locks[lockId];
        TierAssignment memory t = tokenTiers[tokenId];
        if (!t.assigned) revert TierNotAssigned(tokenId);
        if (t.tier != lock.tier) revert TierMismatch(tokenId, t.tier, lock.tier);
        _tokenOwner(tokenId);
        _checkFace(lock.tier, lock.faceValueETH);
    }

    function _requireBoundAccount(uint256 tokenId) private view returns (address account) {
        account = IERC6551RegistryLifecycle(REGISTRY).account(
            accountImplementation, ACCOUNT_SALT, CHAIN_ID, COLLECTION, tokenId
        );
        if (account == address(0) || account.code.length == 0) {
            revert AccountNotDeployed(account);
        }
        (bool ok, bytes memory data) =
            account.staticcall(abi.encodeWithSelector(IERC6551AccountLifecycle.token.selector));
        if (!ok || data.length < 96) revert AccountNotBound(account, tokenId);
        (uint256 cid, address tc, uint256 tid) = abi.decode(data, (uint256, address, uint256));
        if (cid != CHAIN_ID || tc != COLLECTION || tid != tokenId) {
            revert AccountNotBound(account, tokenId);
        }
    }

    function _recordBound(uint256 lockId, uint256 tokenId, address account) private {
        Lock storage lock = _locks[lockId];
        State old = lock.state;
        lock.state = State.Bound;
        lock.boundAt = block.timestamp;
        lock.expiresAt = block.timestamp + LOCK_TERM;
        lock.account = account;
        lock.faceValueUSD = (lock.faceValueETH * _ethUsd()) / 1e18;
        lock.tokenIds.push(tokenId);
        tokenAccount[tokenId] = account;
        tokenIdLocked[tokenId] = true;
        tokenIdToLockId[tokenId] = lockId;
        emit LockStateChanged(lockId, uint8(old), uint8(State.Bound));
    }

    function _emitBound(uint256 lockId, uint256 tokenId, address account, uint256 face) private {
        Lock storage lock = _locks[lockId];
        emit RightBound(lockId, tokenId, account);
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        emit MintingRightsLocked(
            lockId, ids, face, lock.faceValueUSD, lock.purpose, lock.expiresAt
        );
    }

    // ── Bridge reporting: Financed, repayment, accrual ─────────────────

    /// @notice The wired bridge reports a funded loan for a bound right. The
    ///         due date must be in the future and within the 730-day expiry
    ///         (LoanOutlivesCollateral otherwise), so collateral can never
    ///         expire before the loan.
    function reportFinancing(uint256 lockId, uint256 loanId, uint256 principalUsdc, uint256 dueAt)
        external
        onlyBridge
        whenNotPaused
    {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Bound) revert LockNotInState(lockId, uint8(lock.state));
        if (loanId == 0) revert NoTokens();
        if (principalUsdc == 0) revert ZeroAmount();
        if (dueAt <= block.timestamp) revert LoanDueInPast(dueAt);
        if (dueAt > lock.expiresAt) revert LoanOutlivesCollateral(dueAt, lock.expiresAt);

        State old = lock.state;
        lock.state = State.Financed;
        lock.loanId = loanId;
        lock.principalUsdc = principalUsdc;
        lock.claimUsdc = principalUsdc;
        lock.dueAt = dueAt;

        emit LockStateChanged(lockId, uint8(old), uint8(State.Financed));
        emit LockFinanced(lockId, loanId, principalUsdc, dueAt);
    }

    /// @notice The bridge reports accrued interest or fees; they add to the
    ///         claim and are never treated as principal.
    function reportAccrual(uint256 lockId, uint256 amountUsdc) external onlyBridge {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Financed && lock.state != State.Defaulted) {
            revert LockNotInState(lockId, uint8(lock.state));
        }
        if (amountUsdc == 0) revert ZeroAmount();
        lock.accruedUsdc += amountUsdc;
        lock.claimUsdc += amountUsdc;
        emit AccrualRecorded(lockId, amountUsdc, lock.claimUsdc);
    }

    /// @notice The bridge reports a repayment while the loan is financed. A
    ///         repeated repayment after Repaid is refused (no double credit).
    function reportRepayment(uint256 lockId, uint256 amountUsdc) external onlyBridge {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Financed) revert LockNotInState(lockId, uint8(lock.state));
        if (amountUsdc == 0) revert ZeroAmount();
        if (amountUsdc > lock.claimUsdc) revert AboveClaim(amountUsdc, lock.claimUsdc);

        lock.repaidUsdc += amountUsdc;
        lock.claimUsdc -= amountUsdc;
        if (lock.claimUsdc == 0) {
            State old = lock.state;
            lock.state = State.Repaid;
            emit LockStateChanged(lockId, uint8(old), uint8(State.Repaid));
        }
        emit PaymentRecorded(lockId, amountUsdc, lock.repaidUsdc, lock.claimUsdc);
    }

    // ── Default, recovery, write-off and resolution ────────────────────

    /// @notice Record default once the loan is overdue and a claim remains.
    ///         Only the wired bridge may record it (the owner's `markDefault`
    ///         on the bridge, after the maturity): the guardian cannot record
    ///         a default on its own.
    function recordDefault(uint256 lockId) external onlyBridge {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Financed) revert LockNotInState(lockId, uint8(lock.state));
        if (block.timestamp <= lock.dueAt) revert NotOverdue(lock.dueAt);
        if (lock.claimUsdc == 0) revert ClaimOutstanding(0);

        State old = lock.state;
        lock.state = State.Defaulted;
        emit LockStateChanged(lockId, uint8(old), uint8(State.Defaulted));
        emit DefaultRecorded(lockId, lock.dueAt, lock.claimUsdc);
    }

    /// @notice Record a recovery from the collateral or its proceeds, with a
    ///         unique reference (a repeated reference reverts). A recovery
    ///         below the claim leaves the residual claim outstanding; a
    ///         recovery above the claim records the excess separately
    ///         (ExcessRecovery) under an explicit distribution rule.
    function recordRecovery(uint256 lockId, uint256 amountUsdc, bytes32 recoveryRef)
        external
        onlyGuardianOrBridge
    {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Defaulted) revert LockNotInState(lockId, uint8(lock.state));
        if (amountUsdc == 0) revert ZeroAmount();
        if (recoveryRef == bytes32(0)) revert NoTokens();
        if (recoveryRefs[recoveryRef]) revert DuplicateRecoveryRef(recoveryRef);
        recoveryRefs[recoveryRef] = true;

        if (amountUsdc > lock.claimUsdc) {
            uint256 excess = amountUsdc - lock.claimUsdc;
            lock.recoveredUsdc += lock.claimUsdc;
            lock.excessUsdc += excess;
            lock.claimUsdc = 0;
            emit ExcessRecovery(lockId, excess);
        } else {
            lock.recoveredUsdc += amountUsdc;
            lock.claimUsdc -= amountUsdc;
        }
        emit RecoveryRecorded(lockId, amountUsdc, recoveryRef, lock.recoveredUsdc, lock.claimUsdc);
    }

    /// @notice Record a write-off: a recognised loss, not a repayment. The
    ///         state stays Defaulted and collateral is not released by it.
    function recordWriteOff(uint256 lockId, uint256 amountUsdc) external onlyGuardianOrBridge {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Defaulted) revert LockNotInState(lockId, uint8(lock.state));
        if (amountUsdc == 0) revert ZeroAmount();
        if (amountUsdc > lock.claimUsdc) revert AboveClaim(amountUsdc, lock.claimUsdc);

        lock.writtenOffUsdc += amountUsdc;
        lock.claimUsdc -= amountUsdc;
        emit WriteOffRecorded(lockId, amountUsdc, lock.writtenOffUsdc, lock.claimUsdc);
    }

    /// @notice Resolve a default once every part of the claim is accounted
    ///         for (repaid, recovered or written off). Only then is the debt
    ///         resolved for the unlock rule (the 730-day term).
    function resolveLock(uint256 lockId) external onlyGuardianOrBridge {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Defaulted) revert LockNotInState(lockId, uint8(lock.state));
        if (lock.claimUsdc != 0) revert ClaimOutstanding(lock.claimUsdc);

        State old = lock.state;
        lock.state = State.Resolved;
        emit LockStateChanged(lockId, uint8(old), uint8(State.Resolved));
        emit LockResolved(lockId);
    }

    /// @notice Extend a financed loan's due date. If the new due date is past
    ///         the collateral expiry, the collateral expiry is extended to it
    ///         in the same call; neither may go beyond boundAt + MAX_LOCK_TERM.
    function extendLoan(uint256 lockId, uint256 newDueAt) external onlyOwnerOrGuardian {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Financed) revert LockNotInState(lockId, uint8(lock.state));
        if (newDueAt <= lock.dueAt) revert InvalidDueAt(newDueAt);
        if (newDueAt > lock.boundAt + MAX_LOCK_TERM) {
            revert AboveMaxTerm(newDueAt, lock.boundAt + MAX_LOCK_TERM);
        }

        if (newDueAt > lock.expiresAt) {
            uint256 oldExpiry = lock.expiresAt;
            lock.expiresAt = newDueAt;
            emit LockExpiryExtended(lockId, oldExpiry, newDueAt);
        }
        uint256 oldDue = lock.dueAt;
        lock.dueAt = newDueAt;
        emit LoanExtended(lockId, oldDue, newDueAt);
    }

    /// @notice Release the account's lien before the right is unlocked (the
    ///         repayment path, the no-borrowing path after the 730-day term,
    ///         or the resolved path). Owner-only; refused when no lien is
    ///         set, and refused while a secured obligation remains (Financed
    ///         or Defaulted), so the lender's lien cannot be cleared early.
    function releaseAccountLien(uint256 lockId) external onlyOwner {
        Lock storage lock = _locks[lockId];
        if (lock.account == address(0)) revert LockNotInState(lockId, uint8(lock.state));
        if (IAccountLienLifecycle(lock.account).lienETH() == 0) revert LienNotSet();
        State state = lock.state;
        if (state == State.Bound && block.timestamp < lock.expiresAt) revert LienStillSet();
        if (state != State.Bound && state != State.Repaid && state != State.Resolved) {
            revert LockNotInState(lockId, uint8(state));
        }
        IAccountLienLifecycle(lock.account).releaseLien();
        emit AccountLienReleased(lockId);
    }

    /// @notice The lender takes its lien from the account, after a
    ///         bridge-recorded default (the state is only reachable through
    ///         the bridge's `markDefault`). The account's own call is made by
    ///         its lien controller (this vault), for example a plain ETH
    ///         transfer to the owner wallet. Only the guardian or the wired
    ///         bridge may call it, and only with these limits: the recipient
    ///         is the agreed owner wallet `OWNER` (no other address), the
    ///         value is non-zero and no more than the recorded lien, and the
    ///         value (at the oracle's ETH/USD price) is no more than the
    ///         outstanding claim — any surplus stays in the account for the
    ///         holder. A zero claim (fully written off) has no claim to
    ///         recover; the lien is then released through `releaseAccountLien`.
    function claimAccountLien(uint256 lockId, address to, uint256 value, bytes calldata data)
        external
        onlyGuardianOrBridge
    {
        Lock storage lock = _locks[lockId];
        if (lock.state != State.Defaulted) revert LockNotInState(lockId, uint8(lock.state));
        if (lock.account == address(0)) revert LockNotInState(lockId, uint8(lock.state));
        if (to != OWNER) revert UnauthorisedRecipient(to);
        uint256 lien = IAccountLienLifecycle(lock.account).lienETH();
        if (lien == 0) revert LienNotSet();
        if (value == 0) revert ZeroAmount();
        if (value > lien) revert AboveLien(value, lien);
        uint256 maxETH = _claimInETH(lock.claimUsdc);
        if (value > maxETH) revert AboveObligation(value, maxETH);
        IAccountLienLifecycle(lock.account).claimLien(to, value, data);
        emit AccountLienClaimed(lockId, to, value);
    }

    /// @dev The outstanding claim in ETH wei at the oracle's ETH/USD price,
    ///      rounded up: USDC base units (6 decimals) -> 18-decimal USD ->
    ///      ETH wei. The price read is the vault's tiered oracle; a failed or
    ///      stale read reverts rather than being read as zero.
    function _claimInETH(uint256 claimUsdc) private view returns (uint256) {
        if (claimUsdc == 0) return 0;
        uint256 usd18 = claimUsdc * 1e12;
        uint256 ethUsd = _ethUsd();
        return (usd18 * 1e18 + ethUsd - 1) / ethUsd;
    }

    // ── Unlock: Bound/Repaid/Resolved + 730 days + no debt ─────────────

    /// @notice Unlock a right. Refused before 730 days after binding even if
    ///         repaid or never borrowed; refused in Reserved, Financed,
    ///         Defaulted or already Unlocked; refused while the bridge
    ///         records debt; refused while the account's lien is still set.
    ///         A Bound right that was never borrowed needs no loan to reach
    ///         this once the 730 days have run. After Bound or Repaid the
    ///         account must still hold its own ETH (BackingMoved otherwise).
    ///         A transfer of the NFT never matters here — the lock follows
    ///         the token ID.
    function unlockMintingRights(uint256 lockId) external onlyOwner nonReentrant {
        Lock storage lock = _locks[lockId];
        State state = lock.state;
        if (state != State.Bound && state != State.Repaid && state != State.Resolved) {
            revert LockNotInState(lockId, uint8(state));
        }
        if (block.timestamp < lock.expiresAt) revert LockNotElapsed(lock.expiresAt);
        _requireNoBridgeDebt(lockId);

        uint256 face = lock.faceValueETH;
        address account = lock.account;
        if (IAccountLienLifecycle(account).lienETH() != 0) revert LienStillSet();
        if (state == State.Bound || state == State.Repaid) {
            uint256 backing = account.balance;
            if (backing < face) revert BackingMoved(backing, face);
        }

        _onUnlock(lockId);

        State old = lock.state;
        lock.state = State.Unlocked;
        totalLockedFaceETH -= face;
        uint256 n = lock.tokenIds.length;
        for (uint256 i = 0; i < n; i++) {
            uint256 id = lock.tokenIds[i];
            tokenIdLocked[id] = false;
            tokenIdToLockId[id] = 0;
        }
        emit LockStateChanged(lockId, uint8(old), uint8(State.Unlocked));
        emit MintingRightsUnlocked(lockId);
    }

    // ── Views ─────────────────────────────────────────────────────────

    function owner() external pure returns (address) {
        return OWNER;
    }

    function stateOf(uint256 lockId) external view returns (State) {
        return _locks[lockId].state;
    }

    function isMintingRightLocked(uint256 tokenId) external view returns (bool) {
        return tokenIdLocked[tokenId];
    }

    function lockBound(uint256 lockId) external view returns (bool) {
        return _locks[lockId].state != State.Reserved && _locks[lockId].state != State.None;
    }

    /// @notice The layer's gate read: a Defaulted or Resolved (post-default)
    ///         lock reads liquidated. The vault has no separate liquidation
    ///         flag — default is the seizure state, in which the lender's
    ///         lien claim starts, and Resolved is only reached from Defaulted
    ///         once the claim is fully accounted for.
    function lockLiquidated(uint256 lockId) external view returns (bool) {
        State s = _locks[lockId].state;
        return s == State.Defaulted || s == State.Resolved;
    }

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
        )
    {
        Lock storage lock = _locks[lockId];
        return (
            lock.tokenIds,
            lock.faceValueETH,
            lock.faceValueUSD,
            lock.boundAt,
            lock.expiresAt,
            lock.state != State.None && lock.state != State.Unlocked,
            lock.purpose
        );
    }

    function claimOf(uint256 lockId)
        external
        view
        returns (
            uint256 principalUsdc,
            uint256 accruedUsdc,
            uint256 repaidUsdc,
            uint256 recoveredUsdc,
            uint256 writtenOffUsdc,
            uint256 excessUsdc,
            uint256 claimUsdc,
            uint256 loanId,
            uint256 dueAt
        )
    {
        Lock storage lock = _locks[lockId];
        return (
            lock.principalUsdc,
            lock.accruedUsdc,
            lock.repaidUsdc,
            lock.recoveredUsdc,
            lock.writtenOffUsdc,
            lock.excessUsdc,
            lock.claimUsdc,
            lock.loanId,
            lock.dueAt
        );
    }

    function calculateFaceValue(uint256[] calldata tokenIds)
        external
        view
        returns (uint256 faceETH, uint256 faceUSD)
    {
        if (tokenIds.length == 0) revert NoTokens();
        for (uint256 i = 0; i < tokenIds.length; i++) {
            uint256 id = tokenIds[i];
            if (id == EXCLUDED_TOKEN_ID_A || id == EXCLUDED_TOKEN_ID_B) {
                revert ExcludedTokenId(id);
            }
            TierAssignment memory t = tokenTiers[id];
            if (!t.assigned) revert TierNotAssigned(id);
            if (t.tier >= TIER_COUNT) revert InvalidTier(id, t.tier);
            faceETH += _tierFaceETH(t.tier);
        }
        faceUSD = (faceETH * _ethUsd()) / 1e18;
    }

    // ── Internals ─────────────────────────────────────────────────────

    function _tierFaceETH(uint8 tier) private pure returns (uint256) {
        if (tier == TIER_EPIC_ID) return EPIC_FACE_ETH;
        if (tier == TIER_SUPER_RARE_ID) return SUPER_RARE_FACE_ETH;
        if (tier == TIER_RARE_ID) return RARE_FACE_ETH;
        if (tier == TIER_STANDARD_ID) return STANDARD_FACE_ETH;
        revert InvalidTierParam(tier);
    }

    function _checkFace(uint8 tier, uint256 faceETH) private view {
        uint256 floorETH = _tierFloor(tier);
        uint256 diff = faceETH > floorETH ? faceETH - floorETH : floorETH - faceETH;
        if (diff * 10000 > faceETH * SNAPSHOT_MAX_DEV_BPS) {
            revert PriceDeviation(faceETH, floorETH, SNAPSHOT_MAX_DEV_BPS);
        }
    }

    function _tierFloor(uint8 tier) private view returns (uint256 floorETH) {
        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBFloorOracleTieredLifecycle.getTierFloorETH.selector, tier)
        );
        if (!ok) _revertWith(data);
        if (data.length < 32) revert FloorUnavailable(tier);
        floorETH = abi.decode(data, (uint256));
        if (floorETH == 0) revert FloorUnavailable(tier);
    }

    function _ethUsd() private view returns (uint256) {
        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBFloorOracleTieredLifecycle.getETHUSDPrice.selector)
        );
        if (!ok) _revertWith(data);
        if (data.length < 32) revert PriceUnavailable();
        uint256 price = abi.decode(data, (uint256));
        if (price == 0) revert PriceUnavailable();
        return price;
    }

    function _revertWith(bytes memory data) private pure {
        if (data.length == 0) revert OracleCallFailed();
        assembly {
            revert(add(data, 32), mload(data))
        }
    }

    function _tokenOwner(uint256 tokenId) private view returns (address holder) {
        (bool ok, bytes memory data) = COLLECTION.staticcall(
            abi.encodeWithSelector(IERC721OwnerOfLifecycle.ownerOf.selector, tokenId)
        );
        if (!ok || data.length < 32) revert TokenNotMinted(tokenId);
        holder = abi.decode(data, (address));
        if (holder == address(0)) revert TokenNotMinted(tokenId);
        if (holder != OWNER) revert TokenNotOwnedByVaultOwner(tokenId, holder);
    }

    function _requireNoBridgeDebt(uint256 lockId) private view {
        address bridge = creditBridge;
        if (bridge == address(0)) return;
        (bool ok, bytes memory data) = bridge.staticcall(
            abi.encodeWithSelector(IEWBCreditBridgeLifecycle.outstandingDebt.selector, lockId)
        );
        if (!ok || data.length < 32) revert CreditBridgeUnavailable(lockId);
        uint256 debt = abi.decode(data, (uint256));
        if (debt != 0) revert DebtOutstanding(lockId, debt);
    }

    function _onLock(uint256 lockId, uint256 faceETH) private {
        address bridge = creditBridge;
        if (bridge == address(0)) return;
        (bool ok, bytes memory data) = bridge.call(
            abi.encodeWithSelector(IEWBCreditBridgeLifecycle.onLock.selector, lockId, faceETH)
        );
        if (!ok) revert CreditBridgeCallFailed(lockId, _reason(data));
    }

    function _onUnlock(uint256 lockId) private {
        address bridge = creditBridge;
        if (bridge == address(0)) return;
        (bool ok, bytes memory data) = bridge.call(
            abi.encodeWithSelector(IEWBCreditBridgeLifecycle.onUnlock.selector, lockId)
        );
        if (!ok) revert CreditBridgeCallFailed(lockId, _reason(data));
    }

    function _reason(bytes memory data) private pure returns (string memory) {
        if (data.length < 68) return "";
        if (
            data[0] != bytes1(0x08) || data[1] != bytes1(0xc3) || data[2] != bytes1(0x79)
                || data[3] != bytes1(0xa0)
        ) {
            return "";
        }
        bytes memory body = new bytes(data.length - 4);
        for (uint256 i = 0; i < body.length; i++) {
            body[i] = data[i + 4];
        }
        return abi.decode(body, (string));
    }
}
