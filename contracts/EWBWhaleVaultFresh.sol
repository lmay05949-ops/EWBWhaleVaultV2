// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBWhaleVaultFresh
/// @notice The corrected vault for the three fresh EWB minting rights
///         (22 / 315 / 315 ETH, 652 ETH recorded face). It is a fresh source,
///         not the verified 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529 vault
///         and not the unverified 0x7B9f…9A08 clone, and it replaces neither.
///
/// @dev What it fixes from DEEP-AUDIT-THREE-RIGHTS.md (F-2 to F-7):
///      - F-2: tiers start unlocked in this fresh deployment, so a fresh right
///        can be assigned a tier; `lockTiers()` still freezes them irreversibly.
///      - F-3: each right's face is checked against its own tier floor from
///        `oracle.getTierFloorETH(tier)`, never a batch average against one
///        floor. The ±5% rule keeps its value: |face - floor| <= 5% of the
///        face (22 ETH accepts 20.9–23.1 ETH; 315 ETH accepts 299.25–330.75
///        ETH). An oracle that reverts `Unavailable()` is bubbled, never read
///        as zero, and a zero answer is refused.
///      - F-4: duplicate token IDs are rejected both within one call and across
///        calls (`DuplicateTokenId`).
///      - F-5: tiers are validated to the deployed numbering (EPIC 0, SUPER_RARE
///        1, RARE 2, STANDARD 3); a tier outside 0–3 is refused rather than
///        priced as STANDARD. Token IDs 636 and 640 are excluded on-chain. The
///        token must be minted and held by the agreed administrator wallet;
///        its owner is read with `ownerOf` before any face is recorded.
///      - F-6: `TOTAL_CREDIT_ETH` (6,391 ETH) and a 700 ETH per-lock maximum
///        are enforced; a lock needs a purpose and a future (or recorded zero)
///        expiry; unlock and liquidation read the credit bridge's debt and
///        refuse while any is outstanding; a bridge call that fails reverts the
///        vault's call instead of being swallowed; `revalueLock` refuses a face
///        below the bridge's required value.
///      - F-7: `setCreditBridge` is owner-only, one-time, and accepts only a
///        contract whose `whaleVault()` points back at this vault.
///
/// @dev Lock before mint, and the ERC-6551 account:
///      - The collection mints random token IDs and does not read this vault
///        (F-1), so a fresh right is either reserved before mint
///        (`reserveRight`) and bound to the actual minted token ID afterwards
///        (`bindRight`), or locked directly with its minted IDs
///        (`lockMintingRights`). A guessed or predicted token ID is never
///        booked: `reserveRight` holds no token ID, and `bindRight` reads the
///        actual owner with `ownerOf`.
///      - Each bound right has its own ERC-6551 account from the canonical
///        registry (0x000000006551c19487814612e58FE06813775758), created for
///        the actual token ID before binding. The account must already have code
///        and return `token()` bound to this chain, this collection and this
///        token ID, and its own WETH balance (`WETH.balanceOf(account)`) must
///        cover the right's own face (22 / 315 / 315) at the moment the right
///        is bound, or the binding is refused (`BackingShort`). Backing is
///        never pooled: a balance at another account does not count. Accounts
///        exist only while `accountImplementation` has code; the constructor
///        refuses an implementation with no code (F-8).
///      - Liquidation is held in the ERC-6551 account: `liquidateLock` moves
///        nothing and names the token's own account as the recipient. WETH
///        backing in the account is verified separately by EWBBackingVerifier;
///        it is not ETH held here and not USDC.
///      - This vault records face values and accounts. It holds no ETH, no
///        WETH and no USDC, and it moves none.
///      - The owner is the agreed administrator wallet, fixed at
///        0xc82A59594560A3010F336ebe2e9CC4794DCD46cf (R2.9), matching the
///        deployed vault's constant owner with no transfer function.
///      - Not deployed and not audited.
interface IEWBFloorOracleTiered {
    function getTierFloorETH(uint8 tier) external view returns (uint256);

    function getETHUSDPrice() external view returns (uint256);
}

interface IERC721OwnerOfFresh {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IERC6551RegistryFresh {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address account);

    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external view returns (address account);
}

interface IERC6551AccountFresh {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

/// @notice The credit bridge's own interface, matching the deployed bridge's ABI
///         in EWB-Lock-Adapter/abi/EWBCreditBridge.json: `whaleVault()` points
///         back at the vault, `deployedForLock(lockId)` is the credit deployed
///         against a lock (ETH wei), `ltvBps()` is the bridge's discretionary
///         LTV, and `onLock`/`onUnlock` are the vault's callbacks.
interface IEWBCreditBridgeGuard {
    function whaleVault() external view returns (address);

    function onLock(uint256 lockId, uint256 faceValueETH) external;

    function onUnlock(uint256 lockId) external;

    function deployedForLock(uint256 lockId) external view returns (uint256);

    function ltvBps() external view returns (uint256);
}

interface IERC20BackingFresh {
    function balanceOf(address account) external view returns (uint256);
}

contract EWBWhaleVaultFresh {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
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

    struct TierAssignment {
        uint8 tier;
        bool assigned;
    }

    struct Lock {
        uint256[] tokenIds;
        uint256 faceValueETH;
        uint256 faceValueUSD;
        uint256 lockedAt;
        uint256 expiresAt;
        string purpose;
        address account;
        uint8 tier;
        bool active;
        bool bound;
        bool liquidated;
    }

    address public immutable oracle;
    address public immutable accountImplementation;

    address public creditBridge;

    bool public paused;
    bool public tiersLocked;
    uint256 public lockCount;
    uint256 public totalLockedFaceETH;

    mapping(uint256 => TierAssignment) public tokenTiers;
    mapping(uint256 => bool) public tokenIdLocked;
    mapping(uint256 => uint256) public tokenIdToLockId;
    mapping(uint256 => address) public tokenAccount;
    mapping(uint256 => Lock) private _locks;

    event RightReserved(
        uint256 indexed lockId,
        uint8 tier,
        uint256 faceValueETH,
        string purpose,
        uint256 expiresAt
    );
    event RightBound(uint256 indexed lockId, uint256 indexed tokenId, address account);
    event MintingRightsLocked(
        uint256 indexed lockId,
        uint256[] tokenIds,
        uint256 faceValueETH,
        uint256 faceValueUSD,
        string purpose,
        uint256 expiresAt
    );
    event MintingRightsUnlocked(uint256 indexed lockId);
    event LockRevalued(
        uint256 indexed lockId,
        uint256 oldETH,
        uint256 newETH,
        uint256 oldUSD,
        uint256 newUSD
    );
    event LockLiquidated(uint256 indexed lockId, address indexed account, uint256 faceValueETH);
    event CreditBridgeSet(address bridge);
    event TiersLocked();
    event PausedStateChanged(bool paused);

    error NotOwner();
    error InvalidAddress();
    error ContractPaused();
    error InvalidTier(uint256 tokenId, uint8 tier);
    error InvalidTierParam(uint8 tier);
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
    error AboveLockMax(uint256 faceETH, uint256 maxFaceETH);
    error TotalCreditExceeded(uint256 total, uint256 cap);
    error AccountImplementationNotDeployed(address implementation);
    error AccountNotDeployed(address account);
    error AccountNotBound(address account, uint256 tokenId);
    error BackingShort(address account, uint256 balanceWETH, uint256 requiredWETH);
    error LockNotFound(uint256 lockId);
    error LockNotActive(uint256 lockId);
    error LockNotBound(uint256 lockId);
    error LockNotExpired(uint256 lockId, uint256 expiresAt);
    error LockIsLiquidated(uint256 lockId);
    error AlreadyLiquidated(uint256 lockId);
    error DebtOutstanding(uint256 lockId, uint256 outstanding);
    error CreditBridgeUnavailable(uint256 lockId);
    error CreditBridgeAlreadySet(address bridge);
    error CreditBridgeNotContract(address bridge);
    error CreditBridgeVaultMismatch(address pointed, address expected);
    error CreditBridgeCallFailed(uint256 lockId, string reason);
    error FaceBelowBridgeRequirement(uint256 faceETH, uint256 requiredETH);
    error PriceDeviation(uint256 faceETH, uint256 floorETH, uint256 maxDeviationBps);
    error FloorUnavailable(uint8 tier);
    error PriceUnavailable();
    error OracleCallFailed();

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert ContractPaused();
        _;
    }

    constructor(address oracle_, address accountImplementation_) {
        if (oracle_ == address(0) || oracle_.code.length == 0) revert InvalidAddress();
        if (accountImplementation_.code.length == 0) {
            revert AccountImplementationNotDeployed(accountImplementation_);
        }
        oracle = oracle_;
        accountImplementation = accountImplementation_;
    }

    // ── Configuration ───────────────────────────────────────────────────

    function pause() external onlyOwner {
        paused = true;
        emit PausedStateChanged(true);
    }

    function unpause() external onlyOwner {
        paused = false;
        emit PausedStateChanged(false);
    }

    /// @notice Wire the credit bridge once. The bridge must be a contract and
    ///         must point its `whaleVault()` back at this vault; the pointer
    ///         cannot be changed again, so a miswired bridge is refused rather
    ///         than accepted.
    function setCreditBridge(address bridge_) external onlyOwner {
        if (bridge_ == address(0) || bridge_.code.length == 0) {
            revert CreditBridgeNotContract(bridge_);
        }
        if (creditBridge != address(0)) revert CreditBridgeAlreadySet(creditBridge);
        (bool ok, bytes memory data) =
            bridge_.staticcall(abi.encodeWithSelector(IEWBCreditBridgeGuard.whaleVault.selector));
        if (!ok || data.length < 32) revert CreditBridgeUnavailable(0);
        address pointed = abi.decode(data, (address));
        if (pointed != address(this)) revert CreditBridgeVaultMismatch(pointed, address(this));
        creditBridge = bridge_;
        emit CreditBridgeSet(bridge_);
    }

    // ── Tiers ───────────────────────────────────────────────────────────

    /// @notice Assign tiers before any lock, or while tiers are still unlocked.
    ///         Each tier must be 0–3 (EPIC, SUPER_RARE, RARE, STANDARD); no
    ///         token ID may appear twice in one call, and 636 and 640 are
    ///         excluded from the fresh rights.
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

    /// @notice Freeze the tier table irreversibly, as the deployed vault does.
    function lockTiers() external onlyOwner {
        if (tiersLocked) revert TiersAlreadyLocked();
        tiersLocked = true;
        emit TiersLocked();
    }

    // ── Locking ─────────────────────────────────────────────────────────

    /// @notice Reserve one fresh right before its token is minted. The face is
    ///         the tier's face, checked against the oracle's floor for that
    ///         tier; no token ID is recorded until `bindRight` names the
    ///         actual minted token.
    function reserveRight(uint8 tier, string calldata purpose, uint256 expiresAt)
        external
        onlyOwner
        whenNotPaused
        returns (uint256 lockId)
    {
        if (tier >= TIER_COUNT) revert InvalidTierParam(tier);
        _checkTerms(purpose, expiresAt);
        uint256 faceETH = _tierFaceETH(tier);
        _checkFace(tier, faceETH);

        uint256 nextTotal = totalLockedFaceETH + faceETH;
        if (nextTotal > TOTAL_CREDIT_ETH) revert TotalCreditExceeded(nextTotal, TOTAL_CREDIT_ETH);
        uint256 faceUSD = (faceETH * _ethUsd()) / 1e18;

        lockId = ++lockCount;
        Lock storage lock = _locks[lockId];
        lock.faceValueETH = faceETH;
        lock.faceValueUSD = faceUSD;
        lock.lockedAt = block.timestamp;
        lock.expiresAt = expiresAt;
        lock.purpose = purpose;
        lock.tier = tier;
        lock.active = true;
        totalLockedFaceETH = nextTotal;

        emit RightReserved(lockId, tier, faceETH, purpose, expiresAt);
    }

    /// @notice Bind a reserved right to the actual minted token ID. The token
    ///         must be minted, owned by the administrator wallet, carry the
    ///         reserved tier, and not be 636 or 640; its ERC-6551 account is
    ///         created or read from the canonical registry and must be bound to
    ///         this token. The floor and ETH/USD price are read again, so a
    ///         stale or out-of-range price refuses the binding.
    function bindRight(uint256 lockId, uint256 tokenId) external onlyOwner whenNotPaused {
        Lock storage lock = _locks[lockId];
        if (lock.lockedAt == 0) revert LockNotFound(lockId);
        if (!lock.active) revert LockNotActive(lockId);
        if (lock.bound) revert LockAlreadyBound(lockId);
        if (tokenId == EXCLUDED_TOKEN_ID_A || tokenId == EXCLUDED_TOKEN_ID_B) {
            revert ExcludedTokenId(tokenId);
        }
        if (tokenIdLocked[tokenId]) revert TokenIdAlreadyLocked(tokenId);

        TierAssignment memory t = tokenTiers[tokenId];
        if (!t.assigned) revert TierNotAssigned(tokenId);
        if (t.tier != lock.tier) revert TierMismatch(tokenId, t.tier, lock.tier);
        _tokenOwner(tokenId);
        _checkFace(lock.tier, lock.faceValueETH);

        uint256 faceUSD = (lock.faceValueETH * _ethUsd()) / 1e18;
        address account = _boundAccount(tokenId);
        _requireBacking(account, lock.faceValueETH);

        tokenAccount[tokenId] = account;
        tokenIdLocked[tokenId] = true;
        tokenIdToLockId[tokenId] = lockId;
        lock.tokenIds.push(tokenId);
        lock.account = account;
        lock.bound = true;
        lock.faceValueUSD = faceUSD;

        emit RightBound(lockId, tokenId, account);
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        emit MintingRightsLocked(lockId, ids, lock.faceValueETH, faceUSD, lock.purpose, lock.expiresAt);
        _onLock(lockId, lock.faceValueETH);
    }

    /// @notice Lock already-minted token IDs in one record. Every ID must be
    ///         distinct (in this call and un-locked), outside 636 and 640,
    ///         tiered, held by the administrator wallet, and each right's face
    ///         must be within ±5% of its own tier floor. Each ID's ERC-6551
    ///         account is created/read and bound before the lock is recorded.
    function lockMintingRights(
        uint256[] calldata tokenIds,
        string calldata purpose,
        uint256 expiresAt
    ) external onlyOwner whenNotPaused returns (uint256 lockId) {
        uint256 n = tokenIds.length;
        if (n == 0) revert NoTokens();
        _checkTerms(purpose, expiresAt);

        uint256 faceETH = _validateBatch(tokenIds);
        if (faceETH > MAX_LOCK_FACE_ETH) revert AboveLockMax(faceETH, MAX_LOCK_FACE_ETH);
        uint256 nextTotal = totalLockedFaceETH + faceETH;
        if (nextTotal > TOTAL_CREDIT_ETH) revert TotalCreditExceeded(nextTotal, TOTAL_CREDIT_ETH);
        uint256 faceUSD = (faceETH * _ethUsd()) / 1e18;

        lockId = ++lockCount;
        Lock storage lock = _locks[lockId];
        lock.faceValueETH = faceETH;
        lock.faceValueUSD = faceUSD;
        lock.lockedAt = block.timestamp;
        lock.expiresAt = expiresAt;
        lock.purpose = purpose;
        lock.active = true;
        lock.bound = true;
        lock.tier = n == 1 ? tokenTiers[tokenIds[0]].tier : TIER_COUNT;
        totalLockedFaceETH = nextTotal;

        for (uint256 i = 0; i < n; i++) {
            address account = _recordToken(lockId, tokenIds[i]);
            if (n == 1) lock.account = account;
        }

        uint256[] memory eventIds = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            eventIds[i] = tokenIds[i];
        }
        emit MintingRightsLocked(lockId, eventIds, faceETH, faceUSD, purpose, expiresAt);
        _onLock(lockId, faceETH);
    }

    /// @notice Unlock a lock and free its token IDs. Refused while the credit
    ///         bridge records any outstanding debt on the lock; a failing
    ///         bridge read or callback reverts the unlock instead of being
    ///         swallowed.
    /// @dev KNOWN GAP: the 730-day expiry is NOT enforced here. This function
    ///      never reads lock.expiresAt; it only checks lockedAt, active and
    ///      bridge debt, then calls _onUnlock. Expiry is recorded in the lock
    ///      and used only by liquidate(). The owner can unlock before expiry
    ///      whenever bridge debt is zero. Do not treat unlockMintingRights as
    ///      730-day enforcement until an expiry check is added.
    function unlockMintingRights(uint256 lockId) external onlyOwner {
        Lock storage lock = _locks[lockId];
        if (lock.lockedAt == 0) revert LockNotFound(lockId);
        if (!lock.active) revert LockNotActive(lockId);

        uint256 debt = _debtOf(lockId);
        if (debt != 0) revert DebtOutstanding(lockId, debt);
        _onUnlock(lockId);

        lock.active = false;
        totalLockedFaceETH -= lock.faceValueETH;
        uint256 n = lock.tokenIds.length;
        for (uint256 i = 0; i < n; i++) {
            uint256 id = lock.tokenIds[i];
            tokenIdLocked[id] = false;
            tokenIdToLockId[id] = 0;
        }
        emit MintingRightsUnlocked(lockId);
    }

    /// @notice Restate a lock's face. Refused while liquidated, above the
    ///         per-lock maximum, past the total limit, or below the credit
    ///         bridge's required face value. The USD face is converted again
    ///         at the oracle's current ETH/USD price.
    function revalueLock(uint256 lockId, uint256 newFaceETH) external onlyOwner {
        Lock storage lock = _locks[lockId];
        if (lock.lockedAt == 0) revert LockNotFound(lockId);
        if (!lock.active) revert LockNotActive(lockId);
        if (lock.liquidated) revert LockIsLiquidated(lockId);
        if (newFaceETH == 0) revert ZeroFace();
        if (newFaceETH > MAX_LOCK_FACE_ETH) revert AboveLockMax(newFaceETH, MAX_LOCK_FACE_ETH);

        uint256 required = _requiredFace(lockId);
        if (newFaceETH < required) revert FaceBelowBridgeRequirement(newFaceETH, required);

        uint256 oldETH = lock.faceValueETH;
        uint256 nextTotal = totalLockedFaceETH - oldETH + newFaceETH;
        if (nextTotal > TOTAL_CREDIT_ETH) revert TotalCreditExceeded(nextTotal, TOTAL_CREDIT_ETH);
        uint256 newUSD = (newFaceETH * _ethUsd()) / 1e18;
        uint256 oldUSD = lock.faceValueUSD;

        lock.faceValueETH = newFaceETH;
        lock.faceValueUSD = newUSD;
        totalLockedFaceETH = nextTotal;
        emit LockRevalued(lockId, oldETH, newFaceETH, oldUSD, newUSD);
    }

    /// @notice Mark a lock liquidated: past its term, or while the credit
    ///         bridge records debt on it. Liquidation is held in the right's
    ///         own ERC-6551 account: this vault moves no ETH, no WETH and no
    ///         token, and the account is named as the recipient.
    function liquidateLock(uint256 lockId) external onlyOwner {
        Lock storage lock = _locks[lockId];
        if (lock.lockedAt == 0) revert LockNotFound(lockId);
        if (!lock.active) revert LockNotActive(lockId);
        if (!lock.bound) revert LockNotBound(lockId);
        if (lock.liquidated) revert AlreadyLiquidated(lockId);

        uint256 debt = _debtOf(lockId);
        bool expired = lock.expiresAt != 0 && block.timestamp >= lock.expiresAt;
        if (!expired && debt == 0) revert LockNotExpired(lockId, lock.expiresAt);

        lock.liquidated = true;
        emit LockLiquidated(lockId, lock.account, lock.faceValueETH);
    }

    // ── Views ───────────────────────────────────────────────────────────

    function owner() external pure returns (address) {
        return OWNER;
    }

    function isMintingRightLocked(uint256 tokenId) external view returns (bool) {
        return tokenIdLocked[tokenId];
    }

    function lockAccount(uint256 lockId) external view returns (address) {
        return _locks[lockId].account;
    }

    function lockBound(uint256 lockId) external view returns (bool) {
        return _locks[lockId].bound;
    }

    function lockLiquidated(uint256 lockId) external view returns (bool) {
        return _locks[lockId].liquidated;
    }

    /// @notice The recipient of a liquidation: the bound right's own ERC-6551
    ///         account. Reverts when the lock is not bound or has no account.
    function liquidationRecipient(uint256 lockId) external view returns (address) {
        Lock storage lock = _locks[lockId];
        if (lock.lockedAt == 0) revert LockNotFound(lockId);
        if (!lock.bound || lock.account == address(0)) revert LockNotBound(lockId);
        return lock.account;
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
            lock.lockedAt,
            lock.expiresAt,
            lock.active,
            lock.purpose
        );
    }

    /// @notice The face of the named tokens from their assigned tiers, and the
    ///         same value in USD at the oracle's ETH/USD price. A view only:
    ///         no lock is recorded and nothing is reserved.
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

    // ── Internals ───────────────────────────────────────────────────────

    function _tierFaceETH(uint8 tier) private pure returns (uint256) {
        if (tier == TIER_EPIC_ID) return EPIC_FACE_ETH;
        if (tier == TIER_SUPER_RARE_ID) return SUPER_RARE_FACE_ETH;
        if (tier == TIER_RARE_ID) return RARE_FACE_ETH;
        if (tier == TIER_STANDARD_ID) return STANDARD_FACE_ETH;
        revert InvalidTierParam(tier);
    }

    function _checkTerms(string memory purpose, uint256 expiresAt) private view {
        if (bytes(purpose).length == 0) revert EmptyPurpose();
        if (expiresAt != 0 && expiresAt <= block.timestamp) revert ExpiryInPast();
    }

    /// @dev The ±5% rule, against the right's own face: 22 ETH accepts a floor
    ///      of 20.9–23.1 ETH and 315 ETH accepts 299.25–330.75 ETH.
    function _checkFace(uint8 tier, uint256 faceETH) private view {
        uint256 floorETH = _tierFloor(tier);
        uint256 diff = faceETH > floorETH ? faceETH - floorETH : floorETH - faceETH;
        if (diff * 10000 > faceETH * SNAPSHOT_MAX_DEV_BPS) {
            revert PriceDeviation(faceETH, floorETH, SNAPSHOT_MAX_DEV_BPS);
        }
    }

    function _tierFloor(uint8 tier) private view returns (uint256 floorETH) {
        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBFloorOracleTiered.getTierFloorETH.selector, tier)
        );
        if (!ok) _revertWith(data);
        if (data.length < 32) revert FloorUnavailable(tier);
        floorETH = abi.decode(data, (uint256));
        if (floorETH == 0) revert FloorUnavailable(tier);
    }

    function _ethUsd() private view returns (uint256) {
        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBFloorOracleTiered.getETHUSDPrice.selector)
        );
        if (!ok) _revertWith(data);
        if (data.length < 32) revert PriceUnavailable();
        uint256 price = abi.decode(data, (uint256));
        if (price == 0) revert PriceUnavailable();
        return price;
    }

    /// @dev Reverts with the oracle's own reason (for example `Unavailable()`)
    ///      rather than treating a failed read as zero.
    function _revertWith(bytes memory data) private pure {
        if (data.length == 0) revert OracleCallFailed();
        assembly {
            revert(add(data, 32), mload(data))
        }
    }

    function _validateBatch(uint256[] memory tokenIds) private view returns (uint256 faceETH) {
        uint256 n = tokenIds.length;
        for (uint256 i = 0; i < n; i++) {
            for (uint256 j = 0; j < i; j++) {
                if (tokenIds[j] == tokenIds[i]) revert DuplicateTokenId(tokenIds[i]);
            }
            uint8 tier;
            uint256 face;
            (tier, face) = _validateTokenForLock(tokenIds[i]);
            if (tier >= TIER_COUNT) revert InvalidTier(tokenIds[i], tier);
            faceETH += face;
        }
    }

    function _validateTokenForLock(uint256 tokenId)
        private
        view
        returns (uint8 tier, uint256 faceETH)
    {
        if (tokenId == EXCLUDED_TOKEN_ID_A || tokenId == EXCLUDED_TOKEN_ID_B) {
            revert ExcludedTokenId(tokenId);
        }
        TierAssignment memory t = tokenTiers[tokenId];
        if (!t.assigned) revert TierNotAssigned(tokenId);
        if (t.tier >= TIER_COUNT) revert InvalidTier(tokenId, t.tier);
        if (tokenIdLocked[tokenId]) revert TokenIdAlreadyLocked(tokenId);
        _tokenOwner(tokenId);
        tier = t.tier;
        faceETH = _tierFaceETH(tier);
        _checkFace(tier, faceETH);
    }

    /// @dev The minted token must be held by the agreed administrator wallet.
    function _tokenOwner(uint256 tokenId) private view returns (address holder) {
        (bool ok, bytes memory data) = COLLECTION.staticcall(
            abi.encodeWithSelector(IERC721OwnerOfFresh.ownerOf.selector, tokenId)
        );
        if (!ok || data.length < 32) revert TokenNotMinted(tokenId);
        holder = abi.decode(data, (address));
        if (holder == address(0)) revert TokenNotMinted(tokenId);
        if (holder != OWNER) revert TokenNotOwnedByVaultOwner(tokenId, holder);
    }

    /// @dev Bind one token to its lock: require its ERC-6551 account to exist
    ///      and hold the right's own WETH backing, then record the links.
    function _recordToken(uint256 lockId, uint256 tokenId) private returns (address account) {
        account = _boundAccount(tokenId);
        _requireBacking(account, _tierFaceETH(tokenTiers[tokenId].tier));
        tokenAccount[tokenId] = account;
        tokenIdLocked[tokenId] = true;
        tokenIdToLockId[tokenId] = lockId;
        _locks[lockId].tokenIds.push(tokenId);
    }

    /// @dev Read the token's ERC-6551 account from the canonical registry and
    ///      require it to be deployed and bound. The account must exist before
    ///      the right is bound: its own WETH backing is checked at that
    ///      account, not pooled across rights.
    function _boundAccount(uint256 tokenId) private view returns (address account) {
        if (accountImplementation.code.length == 0) {
            revert AccountImplementationNotDeployed(accountImplementation);
        }
        account = IERC6551RegistryFresh(REGISTRY).account(
            accountImplementation, ACCOUNT_SALT, CHAIN_ID, COLLECTION, tokenId
        );
        if (account == address(0) || account.code.length == 0) {
            revert AccountNotDeployed(account);
        }
        (bool ok, bytes memory data) =
            account.staticcall(abi.encodeWithSelector(IERC6551AccountFresh.token.selector));
        if (!ok || data.length < 96) revert AccountNotBound(account, tokenId);
        (uint256 cid, address tc, uint256 tid) = abi.decode(data, (uint256, address, uint256));
        if (cid != CHAIN_ID || tc != COLLECTION || tid != tokenId) {
            revert AccountNotBound(account, tokenId);
        }
    }

    /// @dev Each right's own WETH backing: the balance at its own ERC-6551
    ///      account must cover its own face. One account's WETH never backs
    ///      another right.
    function _requireBacking(address account, uint256 requiredWETH) private view {
        uint256 balance = IERC20BackingFresh(WETH).balanceOf(account);
        if (balance < requiredWETH) revert BackingShort(account, balance, requiredWETH);
    }

    function _debtOf(uint256 lockId) private view returns (uint256) {
        address bridge = creditBridge;
        if (bridge == address(0)) return 0;
        (bool ok, bytes memory data) = bridge.staticcall(
            abi.encodeWithSelector(IEWBCreditBridgeGuard.deployedForLock.selector, lockId)
        );
        if (!ok || data.length < 32) revert CreditBridgeUnavailable(lockId);
        return abi.decode(data, (uint256));
    }

    /// @dev The face the bridge's own record requires: the credit it deployed
    ///      against the lock (`deployedForLock`) covered at its own
    ///      discretionary `ltvBps`. Zero when the bridge records no credit.
    function _requiredFace(uint256 lockId) private view returns (uint256) {
        address bridge = creditBridge;
        if (bridge == address(0)) return 0;
        uint256 deployed = _debtOf(lockId);
        if (deployed == 0) return 0;
        (bool ok, bytes memory data) = bridge.staticcall(
            abi.encodeWithSelector(IEWBCreditBridgeGuard.ltvBps.selector)
        );
        if (!ok || data.length < 32) revert CreditBridgeUnavailable(lockId);
        uint256 ltv = abi.decode(data, (uint256));
        if (ltv == 0 || ltv > 10000) revert CreditBridgeUnavailable(lockId);
        return (deployed * 10000 + ltv - 1) / ltv;
    }

    function _onLock(uint256 lockId, uint256 faceETH) private {
        address bridge = creditBridge;
        if (bridge == address(0)) return;
        (bool ok, bytes memory data) = bridge.call(
            abi.encodeWithSelector(IEWBCreditBridgeGuard.onLock.selector, lockId, faceETH)
        );
        if (!ok) revert CreditBridgeCallFailed(lockId, _reason(data));
    }

    function _onUnlock(uint256 lockId) private {
        address bridge = creditBridge;
        if (bridge == address(0)) return;
        (bool ok, bytes memory data) =
            bridge.call(abi.encodeWithSelector(IEWBCreditBridgeGuard.onUnlock.selector, lockId));
        if (!ok) revert CreditBridgeCallFailed(lockId, _reason(data));
    }

    function _reason(bytes memory data) private pure returns (string memory) {
        if (data.length < 68) return "";
        // Error(string) selector: 0x08c379a0.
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
