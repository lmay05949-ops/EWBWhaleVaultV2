// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @title SelectiveLayerPull
/// @notice The selective / cherry-pick layer over the atomic ERC-6551 route:
///         an immutable slice holder for the fixed-supply `AtomicErc6551Token`,
///         gated on the agreed lock being confirmed on-chain **before** any
///         slice is released, and pegged to the dollar (1 slice unit of 18
///         decimals = 1 USDC, as the atomic token is).
///
/// @dev Scope and limits, stated plainly:
///      - **Separate entity.** Its own contract at its own address; it shares
///        no storage with `AtomicErc6551Token`, `AtomicBackedTbaRouter` or
///        `EWBCreditBridge` and changes nothing in any of them. It holds the
///        atomic token it was funded with by transfer and only ever transfers
///        a selected amount of it to the owner wallet.
///      - **Immutable, non-proxy:** every address, the oracle and both caps
///        are constructor arguments stored as `immutable`; no delegatecall,
///        no selfdestruct, no upgrade, no setter, no mint, no burn, no sweep.
///      - **Not an ERC-6551 account and it creates none.** It never calls the
///        registry, `createAccount`, the collection or the vault's
///        `bindRight`. Nothing here is deployed, created or signed.
///      - **Three slices only (`MAX_TRANCHES = 3`):** the three fresh rights
///        (22 / 315 / 315 ETH, 652 ETH face). A lock is a slice identifier;
///        no lock ID and no token ID is written down here — the vault is read
///        for the lock's own state, so nothing is guessed and the old pair
///        (636, 640) is refused.
///      - **What a slice is:** one fresh token, locked inside its **own**
///        ERC-6551 account by the vault (`lockMintingRights`): that account
///        holds the WETH backing for the right's face and is bound to the
///        token, and the vault's lock record is the **right-backed lock for
///        the USDC drawdown** (`EWBCreditBridge` reads the same lock). The
///        drawdown is **USDC only**: the WETH in the account is the backing,
///        not a debt, and no WETH debt is opened anywhere in this flow. Where
///        a bridge address is set (constructor argument), this layer reads it
///        before a slice moves: it must point back at this vault
///        (`whaleVault()`), and the lock's USDC outstanding on the bridge
///        (`outstandingDebt(lockId)`, a `view`) must read zero — so a slice
///        is not released while USDC debt stands on its lock. This layer
///        never creates the account, never calls the registry, never moves
///        WETH or USDC inside it and never calls the bridge's writes.
///      - **The pre-birth gate:** `lockConfirmed(lockId)` is the read the
///        flow uses *before* any ERC-6551 account is created or
///        `AtomicBackedTbaRouter` is run: the lock exists, is active, is not
///        expired, is not liquidated, is bound, records at least one token,
///        and every recorded token's face is within ±5 % of the floor read
///        from the vault's own oracle — its own tier's floor when the oracle
///        answers `TIER_COUNT()` (the fresh tiered `EWBFloorOracleFresh`),
///        or the single `getFloorPriceETH()` floor, with the manual floor's
///        freshness read, when it is the deployed `EWBGorillaOracle`. A read
///        that fails is bubbled as its own reason, never read as zero.
///        `lockReserved` reports only the lock's own state — a reserved lock
///        carries no token ID yet, so no floor number is invented for it.
///      - **The pull gate is that same read**, then the caps, the holder
///        balance, the dollar peg and the exact transfer, in that order; any
///        failure reverts the whole call and no slice moves.
///      - **The dollar peg:** one slice unit (18 decimals) = one USDC. The
///        ceiling is read live as `USDC.balanceOf(backingAddress) * 1e12`,
///        with USDC's own `decimals()` required to answer 6 and the atomic
///        token's `fullyBacked()` required true; a failed read reverts rather
///        than being read as zero. This contract never moves USDC and never
///        redeems; redeeming is the holder's own call.
///      - **The ETH value comes from the lock, not from a balance:** the face
///        (652 ETH across the three fresh rights) is the vault's recorded
///        valuation of the right — not ETH held, not a debt. This contract
///        reads no WETH: no WETH balance is checked, capped or reported as
///        zero, and no WETH debt is opened (USDC only).
///      - **Kept outside:** Aave (E-Mode 0, the section-6c delegation cap),
///        AAVE, CRO, PERP, L1T, L2T and L3T do not back, gate or cap a
///        slice, and `EWBCreditBridge` is not called. Aave is not called.
///      - Not compiled, not deployed, not audited; nothing signed or sent.
contract SelectiveLayerPull {
    // ── Anchored addresses and policy ───────────────────────────────────

    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;

    uint8 public constant DECIMALS = 18;
    uint8 public constant USDC_DECIMALS = 6;

    /// @dev 6-decimal USDC to the 18-decimal slice unit: 1 unit = 1 USDC.
    uint256 public constant UNITS_PER_USDC = 1e12;

    /// @notice The three fresh rights, as slices; nothing outside these three.
    uint256 public constant MAX_TRANCHES = 3;

    /// @notice The ±5 % band the vault itself keeps: |face - floor| <= 5 %.
    uint256 public constant MAX_DEVIATION_BPS = 500;

    uint256 public constant EXCLUDED_TOKEN_ID_A = 636;
    uint256 public constant EXCLUDED_TOKEN_ID_B = 640;

    /// @notice The atomic token this layer holds slices of, the fresh vault
    ///         whose locks are the gate, and that vault's tiered oracle.
    address public immutable token;
    address public immutable vault;
    address public immutable oracle;

    /// @notice The USDC credit bridge (`EWBCreditBridge`) that backs the
    ///         right-backed lock; zero when no bridge is set, in which case no
    ///         bridge read is made and none is claimed.
    address public immutable bridge;

    /// @notice Leg B of the two-sided escrow: the escrow contract holding
    ///         the USDC backing. Zero when no leg is wired, in which case no
    ///         escrow read is made and no escrow is claimed.
    address public immutable usdcEscrow;

    /// @notice Owner-approved caps: one call, and the cumulative total of
    ///         one slice (lockId). Both constructor-set, immutable.
    uint256 public immutable maxPerCallUnits;
    uint256 public immutable maxPerLockUnits;

    // ── Reads of this layer's own state ─────────────────────────────────

    uint256 public trancheCount;
    mapping(uint256 => bool) public isTranche;
    mapping(uint256 => uint256) public trancheIndex;
    mapping(uint256 => uint256) public pulledUnits;

    uint256 private _pulling;

    // ── Events and errors ───────────────────────────────────────────────

    event SlicePulled(
        uint256 indexed lockId,
        uint256 indexed trancheIndex,
        uint256 amountUnits,
        uint256 pulledTotalUnits,
        uint256 faceETH,
        uint256 floorETH,
        uint256 usdcCeilingUnits
    );

    error NotOwner();
    error InvalidAddress();
    error NotAContract(address target);
    error VaultOracleMismatch(address vaultOracle, address configuredOracle);
    error BridgeVaultMismatch(address pointed, address expectedVault);
    error UsdcDebtOutstanding(uint256 lockId, uint256 outstandingUsdc);
    error TokenUsdcMismatch(address tokenUsdc, address configuredUsdc);
    error CapNotSet();
    error CapAboveLockCap(uint256 maxPerCallUnits, uint256 maxPerLockUnits);
    error ZeroAmount();
    error ExcludedTokenId(uint256 tokenId);
    error LockNotConfirmed(uint256 lockId);
    error AboveTrancheCount(uint256 lockId, uint256 count, uint256 maxTranches);
    error AbovePerCallCap(uint256 amountUnits, uint256 maxPerCallUnits);
    error AboveTrancheCap(uint256 lockId, uint256 nextUnits, uint256 maxPerLockUnits);
    error InsufficientSliceBalance(uint256 lockId, uint256 held, uint256 amountUnits);
    error PegShort(uint256 ceilingUnits, uint256 supplyUnits);
    error PegUnavailable();
    error UsdcEscrowShort(uint256 escrowUsdc, uint256 supplyUnits);
    error UsdcEscrowUnavailable();
    error UnexpectedUsdcDecimals(uint8 decimals);
    error OracleNotTiered(address oracle);
    error OracleFloorStale(uint256 setAt, uint256 maxAge);
    error InvalidTier(uint256 tokenId, uint8 tier);
    error OracleFloorZero(uint8 tier);
    error OracleFloorUnavailable(uint8 tier);
    error PriceDeviation(uint256 tokenFaceETH, uint256 floorETH, uint256 maxDeviationBps);
    error SliceTransferFailed();
    error SliceTransferMismatch(uint256 beforeOwner, uint256 afterOwner, uint256 expected);
    error Reentrant();

    // ── Modifiers ───────────────────────────────────────────────────────

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    modifier nonReentrant() {
        if (_pulling != 0) revert Reentrant();
        _pulling = 1;
        _;
        _pulling = 0;
    }

    /// @param token_ the deployed AtomicErc6551Token (fixed supply, USDC backed)
    /// @param vault_ the fresh vault whose locks are the gate (0x7048…b07529,
    ///               verified, or a fresh verified deployment — never assumed)
    /// @param oracle_ the oracle the vault itself points at (`oracle()`), or
    ///                the constructor refuses; it may be the fresh tiered
    ///                `EWBFloorOracleFresh` (per-tier floors) or the deployed
    ///                single-floor `EWBGorillaOracle` (one floor, manual-floor
    ///                freshness read). Whichever it is, it must have code.
    /// @param maxPerCallUnits_ most one `pull` may move, in slice units
    /// @param maxPerLockUnits_ most one slice may move in total, cumulative
    constructor(
        address token_,
        address vault_,
        address oracle_,
        address bridge_,
        address usdcEscrow_,
        uint256 maxPerCallUnits_,
        uint256 maxPerLockUnits_
    ) {
        if (msg.sender != OWNER) revert NotOwner();
        if (token_ == address(0) || vault_ == address(0) || oracle_ == address(0)) {
            revert InvalidAddress();
        }
        if (token_.code.length == 0) revert NotAContract(token_);
        if (vault_.code.length == 0) revert NotAContract(vault_);
        if (oracle_.code.length == 0) revert NotAContract(oracle_);
        if (usdcEscrow_ != address(0) && usdcEscrow_.code.length == 0) {
            revert NotAContract(usdcEscrow_);
        }
        if (bridge_ != address(0)) {
            if (bridge_.code.length == 0) revert NotAContract(bridge_);
            if (IEWBCreditBridgeSelective(bridge_).whaleVault() != vault_) {
                revert BridgeVaultMismatch(
                    IEWBCreditBridgeSelective(bridge_).whaleVault(), vault_
                );
            }
        }

        if (IEWBWhaleVaultSelective(vault_).oracle() != oracle_) {
            revert VaultOracleMismatch(IEWBWhaleVaultSelective(vault_).oracle(), oracle_);
        }

        if (IAtomicTokenSelective(token_).USDC() != USDC) {
            revert TokenUsdcMismatch(IAtomicTokenSelective(token_).USDC(), USDC);
        }

        if (maxPerCallUnits_ == 0 || maxPerLockUnits_ == 0) revert CapNotSet();
        if (maxPerCallUnits_ > maxPerLockUnits_) {
            revert CapAboveLockCap(maxPerCallUnits_, maxPerLockUnits_);
        }

        token = token_;
        vault = vault_;
        oracle = oracle_;
        bridge = bridge_;
        usdcEscrow = usdcEscrow_;
        maxPerCallUnits = maxPerCallUnits_;
        maxPerLockUnits = maxPerLockUnits_;
    }

    // ── The one move: cherry-pick a slice to the owner wallet ──────────

    /// @notice Move exactly `amountUnits` of the atomic token held by this
    ///         layer to `OWNER`, for one selected slice (`lockId`), once that
    ///         lock is confirmed on-chain. Nothing else moves: no other slice
    ///         is touched, no other balance changes, no USDC moves, no
    ///         account is created.
    function pull(uint256 lockId, uint256 amountUnits)
        external
        onlyOwner
        nonReentrant
        returns (uint256 moved)
    {
        if (amountUnits == 0) revert ZeroAmount();

        uint256 faceETH;
        uint256 floorETH;
        {
            bool ok;
            (ok, faceETH, floorETH) = _gate(lockId);
            if (!ok) revert LockNotConfirmed(lockId);
        }

        // Backed by the lock bridge, USDC only: no WETH debt exists, and a
        // slice is not released while USDC debt stands on its lock.
        if (bridge != address(0)) {
            uint256 outstanding = IEWBCreditBridgeSelective(bridge).outstandingDebt(lockId);
            if (outstanding != 0) revert UsdcDebtOutstanding(lockId, outstanding);
        }

        {
            if (!isTranche[lockId]) {
                if (trancheCount >= MAX_TRANCHES) {
                    revert AboveTrancheCount(lockId, trancheCount, MAX_TRANCHES);
                }
                trancheCount += 1;
                isTranche[lockId] = true;
                trancheIndex[lockId] = trancheCount;
            }
        }

        if (amountUnits > maxPerCallUnits) {
            revert AbovePerCallCap(amountUnits, maxPerCallUnits);
        }
        uint256 nextUnits = pulledUnits[lockId] + amountUnits;
        if (nextUnits > maxPerLockUnits) {
            revert AboveTrancheCap(lockId, nextUnits, maxPerLockUnits);
        }

        {
            uint256 held = IERC20Selective(token).balanceOf(address(this));
            if (held < amountUnits) {
                revert InsufficientSliceBalance(lockId, held, amountUnits);
            }
        }

        uint256 ceilingUnits = _requirePeg();

        {
            uint256 beforeOwner = IERC20Selective(token).balanceOf(OWNER);
            if (!IERC20Selective(token).transfer(OWNER, amountUnits)) {
                revert SliceTransferFailed();
            }
            uint256 afterOwner = IERC20Selective(token).balanceOf(OWNER);
            if (afterOwner != beforeOwner + amountUnits) {
                revert SliceTransferMismatch(beforeOwner, afterOwner, amountUnits);
            }
        }

        pulledUnits[lockId] = nextUnits;
        moved = amountUnits;

        emit SlicePulled(
            lockId,
            trancheIndex[lockId],
            amountUnits,
            nextUnits,
            faceETH,
            floorETH,
            ceilingUnits
        );
    }

    // ── Views (read-only) ───────────────────────────────────────────────

    /// @notice The pre-birth gate, read alone: the lock exists, is active, is
    ///         not expired and is not liquidated. No floor number is read
    ///         here — a reserved lock carries no token ID yet.
    function lockReserved(uint256 lockId) external view returns (bool) {
        if (lockId == 0) return false;
        (, uint256 faceETH,, uint256 lockedAt, uint256 expiresAt, bool active,) =
            IEWBWhaleVaultSelective(vault).getLock(lockId);
        if (lockedAt == 0 || !active || faceETH == 0) return false;
        if (expiresAt != 0 && block.timestamp >= expiresAt) return false;
        if (IEWBWhaleVaultSelective(vault).lockLiquidated(lockId)) return false;
        return true;
    }

    /// @notice The gate `pull` uses: the lock is reserved, is bound, records
    ///         at least one token, every recorded token is a locked minting
    ///         right that is not 636 or 640, and every recorded token's face
    ///         is within ±5 % of its own tier floor. Reverts with the
    ///         oracle's own reason when the floor cannot be read.
    function lockConfirmed(uint256 lockId) external view returns (bool) {
        (bool ok,,) = _gate(lockId);
        return ok;
    }

    /// @notice The dollar ceiling, read live: the USDC at the atomic token's
    ///         own backing address, in 18-decimal slice units (6-decimal USDC
    ///         * 1e12). A failed or non-6-decimal USDC read reverts instead
    ///         of being read as zero.
    function peggedCeilingUnits() external view returns (uint256) {
        return _usdcCeilingUnits();
    }

    /// @notice Whether the dollar peg holds right now: the atomic token's own
    ///         `fullyBacked()` reads true and the live ceiling covers the
    ///         whole supply.
    function isPegged() external view returns (bool) {
        uint256 supply = IAtomicTokenSelective(token).totalSupply();
        if (supply == 0) return false;
        if (!IAtomicTokenSelective(token).fullyBacked()) return false;
        return _usdcCeilingUnits() >= supply;
    }

    /// @notice The most this layer may still pull for one slice, as read.
    function remainingUnits(uint256 lockId) external view returns (uint256) {
        uint256 pulled = pulledUnits[lockId];
        return maxPerLockUnits > pulled ? maxPerLockUnits - pulled : 0;
    }

    // ── Internals ───────────────────────────────────────────────────────

    /// @dev One read, one answer: the lock is confirmed, and the face and
    ///      floor totals of its recorded tokens as read. Nothing is inferred.
    function _gate(uint256 lockId) private view returns (bool, uint256, uint256) {
        if (lockId == 0) return (false, 0, 0);

        uint256[] memory tokenIds;
        uint256 faceETH;
        uint256 lockedAt;
        uint256 expiresAt;
        bool active;
        (tokenIds, faceETH,, lockedAt, expiresAt, active,) =
            IEWBWhaleVaultSelective(vault).getLock(lockId);

        if (lockedAt == 0 || !active || faceETH == 0) return (false, 0, 0);
        if (expiresAt != 0 && block.timestamp >= expiresAt) return (false, 0, 0);
        if (IEWBWhaleVaultSelective(vault).lockLiquidated(lockId)) return (false, 0, 0);
        if (!IEWBWhaleVaultSelective(vault).lockBound(lockId)) return (false, 0, 0);
        if (tokenIds.length == 0) return (false, 0, 0);

        (uint256 faceETHTotal, uint256 floorETHTotal) = _band(tokenIds);
        if (faceETHTotal == 0 || floorETHTotal == 0) return (false, 0, 0);
        return (true, faceETHTotal, floorETHTotal);
    }

    /// @dev Per-token band read, as the vault itself keeps it: each token's
    ///      tier is read from the vault, the floor from the vault's oracle —
    ///      that tier's own floor when the oracle answers `TIER_COUNT()`, or
    ///      the single `getFloorPriceETH()` floor otherwise — and the token's
    ///      face from the vault's `calculateFaceValue`.
    function _band(uint256[] memory tokenIds)
        private
        view
        returns (uint256 faceETHTotal, uint256 floorETHTotal)
    {
        uint256 n = tokenIds.length;
        uint256[] memory one = new uint256[](1);
        bool tiered = _isTieredOracle(oracle);
        for (uint256 i = 0; i < n; i++) {
            uint256 id = tokenIds[i];
            if (id == EXCLUDED_TOKEN_ID_A || id == EXCLUDED_TOKEN_ID_B) {
                revert ExcludedTokenId(id);
            }
            if (!IEWBWhaleVaultSelective(vault).isMintingRightLocked(id)) {
                return (0, 0);
            }
            (uint8 tier, bool assigned) = IEWBWhaleVaultSelective(vault).tokenTiers(id);
            if (!assigned) return (0, 0);
            if (tier >= 4) revert InvalidTier(id, tier);

            uint256 floorETH = tiered ? _tierFloor(tier) : _legacyFloor();
            one[0] = id;
            (uint256 tokenFace,) =
                IEWBWhaleVaultSelective(vault).calculateFaceValue(one);
            if (tokenFace == 0) return (0, 0);

            uint256 diff =
                tokenFace > floorETH ? tokenFace - floorETH : floorETH - tokenFace;
            if (diff * 10000 > tokenFace * MAX_DEVIATION_BPS) {
                revert PriceDeviation(tokenFace, floorETH, MAX_DEVIATION_BPS);
            }
            faceETHTotal += tokenFace;
            floorETHTotal += floorETH;
        }
    }

    /// @dev The deployed single-floor oracle (`EWBGorillaOracle`): one floor
    ///      plus its manual-floor freshness read, as `EWBCreditBridge` reads
    ///      it. A stale, missing or zero floor reverts, never zero-answered.
    function _legacyFloor() private view returns (uint256 floorETH) {
        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBLegacyOracleSelective.getFloorPriceETH.selector)
        );
        if (!ok) _revertWith(data);
        if (data.length < 32) revert OracleFloorUnavailable(0);
        floorETH = abi.decode(data, (uint256));
        if (floorETH == 0) revert OracleFloorZero(0);

        (ok, data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBLegacyOracleSelective.useManualFloor.selector)
        );
        if (!ok || data.length < 32) revert OracleFloorUnavailable(0);
        if (!abi.decode(data, (bool))) return floorETH;

        (bool okSet, bytes memory setData) = oracle.staticcall(
            abi.encodeWithSelector(IEWBLegacyOracleSelective.manualFloorSetAt.selector)
        );
        (bool okAge, bytes memory ageData) = oracle.staticcall(
            abi.encodeWithSelector(IEWBLegacyOracleSelective.manualFloorMaxAge.selector)
        );
        if (!okSet || setData.length < 32 || !okAge || ageData.length < 32) {
            revert OracleFloorUnavailable(0);
        }
        uint256 setAt = abi.decode(setData, (uint256));
        uint256 maxAge = abi.decode(ageData, (uint256));
        if (
            setAt == 0 || maxAge == 0 || block.timestamp < setAt
                || block.timestamp - setAt > maxAge
        ) revert OracleFloorStale(setAt, maxAge);
    }

    function _tierFloor(uint8 tier) private view returns (uint256 floorETH) {
        (bool ok, bytes memory data) = oracle.staticcall(
            abi.encodeWithSelector(IEWBTieredOracleSelective.getTierFloorETH.selector, tier)
        );
        if (!ok) _revertWith(data);
        if (data.length < 32) revert OracleFloorUnavailable(tier);
        floorETH = abi.decode(data, (uint256));
        if (floorETH == 0) revert OracleFloorZero(tier);
    }

    function _requirePeg() private view returns (uint256 ceilingUnits) {
        uint256 supply = IAtomicTokenSelective(token).totalSupply();
        if (supply == 0) revert ZeroAmount();
        ceilingUnits = _usdcCeilingUnits();
        if (!IAtomicTokenSelective(token).fullyBacked() || ceilingUnits < supply) {
            revert PegShort(ceilingUnits, supply);
        }
        if (usdcEscrow != address(0)) {
            uint256 escrowUsdc = _escrowUsdc();
            if (escrowUsdc * UNITS_PER_USDC < supply) {
                revert UsdcEscrowShort(escrowUsdc, supply);
            }
        }
    }

    /// @notice Leg B, as a read: whether the USDC escrow covers the whole
    ///         supply (1 unit = 1 USDC). False when no escrow leg is wired —
    ///         then no escrow is claimed.
    function usdcEscrowCovered() external view returns (bool) {
        if (usdcEscrow == address(0)) return false;
        uint256 supply = IAtomicTokenSelective(token).totalSupply();
        if (supply == 0) return false;
        return _escrowUsdc() * UNITS_PER_USDC >= supply;
    }

    function _escrowUsdc() private view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IERC20Selective.balanceOf.selector, usdcEscrow)
        );
        if (!ok || data.length < 32) revert UsdcEscrowUnavailable();
        return abi.decode(data, (uint256));
    }

    function _usdcCeilingUnits() private view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IERC20Selective.decimals.selector)
        );
        if (!ok || data.length < 32) revert PegUnavailable();
        {
            uint256 raw = abi.decode(data, (uint256));
            if (raw != USDC_DECIMALS) revert UnexpectedUsdcDecimals(uint8(raw));
        }

        address backing = IAtomicTokenSelective(token).backingAddress();
        if (backing == address(0)) revert PegUnavailable();
        (ok, data) = USDC.staticcall(
            abi.encodeWithSelector(IERC20Selective.balanceOf.selector, backing)
        );
        if (!ok || data.length < 32) revert PegUnavailable();
        return abi.decode(data, (uint256)) * UNITS_PER_USDC;
    }

    function _isTieredOracle(address oracle_) private view returns (bool) {
        (bool ok, bytes memory data) = oracle_.staticcall(
            abi.encodeWithSelector(IEWBTieredOracleSelective.TIER_COUNT.selector)
        );
        return ok && data.length >= 32 && abi.decode(data, (uint256)) > 0;
    }

    function _revertWith(bytes memory data) private pure {
        if (data.length == 0) revert PegUnavailable();
        assembly {
            revert(add(data, 32), mload(data))
        }
    }
}

// ── Read-only interfaces (views only; no write is made to any of them) ──

interface IEWBWhaleVaultSelective {
    function oracle() external view returns (address);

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

    function lockBound(uint256 lockId) external view returns (bool);

    function lockLiquidated(uint256 lockId) external view returns (bool);

    function isMintingRightLocked(uint256 tokenId) external view returns (bool);

    function tokenTiers(uint256 tokenId) external view returns (uint8 tier, bool assigned);

    function calculateFaceValue(uint256[] calldata tokenIds)
        external
        view
        returns (uint256 faceETH, uint256 faceUSD);
}

interface IEWBTieredOracleSelective {
    function TIER_COUNT() external view returns (uint8);

    function getTierFloorETH(uint8 tier) external view returns (uint256);

    function getETHUSDPrice() external view returns (uint256);
}

/// @notice The deployed single-floor oracle (`EWBGorillaOracle`): one floor,
///         with its manual-floor freshness read.
interface IEWBLegacyOracleSelective {
    function getFloorPriceETH() external view returns (uint256);

    function useManualFloor() external view returns (bool);

    function manualFloorSetAt() external view returns (uint256);

    function manualFloorMaxAge() external view returns (uint256);

    function getETHUSDPrice() external view returns (uint256);
}

interface IERC20Selective {
    function balanceOf(address account) external view returns (uint256);

    function decimals() external view returns (uint8);

    function transfer(address to, uint256 amount) external returns (bool);
}

interface IAtomicTokenSelective {
    function USDC() external view returns (address);

    function backingAddress() external view returns (address);

    function totalSupply() external view returns (uint256);

    function fullyBacked() external view returns (bool);
}

/// @notice The USDC-only credit bridge (`EWBCreditBridge`), read only: its
///         USDC outstanding on a lock and its own vault pointer.
interface IEWBCreditBridgeSelective {
    function whaleVault() external view returns (address);

    function outstandingDebt(uint256 lockId) external view returns (uint256);
}
