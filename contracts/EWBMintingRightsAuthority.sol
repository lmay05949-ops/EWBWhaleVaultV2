// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface IFacilityRecorder {
    function provider() external view returns (address);
    function authority() external view returns (address);
}

interface IFacilityDebt {
    function balanceOf(address user) external view returns (uint256);
}

interface IAuthorityRegistry {
    function account(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        external
        view
        returns (address);
}

interface IAuthorityAccount {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

interface IAuthorityOracle {
    function getFloorPriceETH() external view returns (uint256);
}

interface IAuthority1271 {
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
}

interface IAuthorityController {
    function owner() external view returns (address);
}

interface IAuthorityDeedSigner {
    function deedSigner() external view returns (address);
}

interface IRecorderUsdcDebt {
    function outstandingByLock(uint256 lockId) external view returns (uint256);
}

interface IBoundDeedKey {
    function deedSigner() external view returns (address);
    function deedSignerRevoked() external view returns (bool);
    function deedAuthority() external view returns (address);
}

interface IAuthorityVault {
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
}

interface IStatusPool {
    function getUserAccountData(address user)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

interface IStatusToken {
    function balanceOf(address account) external view returns (uint256);
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
}

interface IStatusOracle {
    function getAssetPrice(address asset) external view returns (uint256);
}

contract EWBMintingRightsAuthority {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;

    bytes32 private constant ZERO_SALT = bytes32(0);
    bytes4 private constant ERC1271_MAGIC = 0x1626ba7e;
    address public constant WETH_DEBT = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    mapping(address => bool) public approvedImplementations;
    bytes32 public approvedCodeHash;
    uint256 public approvalEpoch;
    mapping(bytes32 => mapping(uint256 => bytes)) private signatures;
    mapping(bytes32 => mapping(uint256 => bytes32)) private approvedDigest;
    mapping(bytes32 => mapping(uint256 => bool)) private balletApproved;
    address public provider;
    error ImplementationNotApproved(address implementation);
    error MissingBoundAccountApproval(uint256 tokenId);
    error InvalidBoundSignature(uint256 tokenId);
    error DebtMismatch();
    event ImplementationApproval(address indexed implementation, bool approved, bytes32 codeHash, uint256 epoch);
    event AccountApproved(bytes32 indexed deedId, uint256 indexed tokenId, address indexed account, bytes32 digest);
    bytes32 private constant DOMAIN =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant APPROVAL = keccak256(
        "DeedApproval(bytes32 deedId,uint256 tokenId,address account,address implementation,bytes32 codeHash,address vault,address recorder,address provider,uint256 epoch)"
    );
    uint256 public constant RIGHT_761 = 761;
    uint256 public constant RIGHT_871 = 871;
    uint256 public constant TERM = 730 days;
    uint256 public constant PROPOSED_VALUE_ETH = 315 ether;
    uint256 public constant DEED_VALUE_ETH = 630 ether;
    /// @notice Default shared facility cap. Ballet may raise it before any draw
    ///         (setFacilityCap), never above the deed's 630 ETH combined face.
    uint256 public constant FACILITY_CAP_WETH = 20 ether;

    address public immutable owner;
    address public immutable implementation;
    address public immutable vault;

    address public recorder;
    uint256 public whaleLockId;
    uint256 public expiresAt;
    uint256 public lockedAt;
    bytes32 public deedHash;
    uint256 public deedValueEth;
    uint256 public oracleFloorEth;

    uint256 public drawnWeth;
    bool public locked;

    mapping(uint256 => address) public boundAccount;
    mapping(uint256 => bool) public authoritySet;
    uint256 public facilityCapWeth = FACILITY_CAP_WETH;

    event AuthoritySet(uint256 indexed tokenId, address account);
    event DeedLocked(uint256 indexed whaleLockId, bytes32 deedHash, uint256 expiresAt, uint256 deedValueEth);
    event RecorderSet(address recorder);
    event FacilityCapSet(uint256 previousCap, uint256 newCap);
    event DrawRecorded(uint256 amountWeth, uint256 debtWeth);
    event RepayRecorded(uint256 amountWeth, uint256 debtWeth);
    event Released(uint256 timestamp);

    error NotOwner();
    error Unauthorized();
    error UnknownRight();
    error RightMinted(uint256 tokenId);
    error NoImplementation();
    error NoVault();
    error AccountNotDeployed(uint256 tokenId, address account);
    error AccountBindingMismatch(uint256 tokenId, address account);
    error NotBound(uint256 tokenId);
    error InvalidState();
    error TermTooShort();
    error OracleUnavailable();
    error VaultLockMismatch();
    error FacilityExceeded(uint256 requestedTotal, uint256 cap);
    error CapAboveCeiling(uint256 newCap, uint256 ceiling);
    error ZeroAmount();
    error RepayExceedsDebt(uint256 amount, uint256 debt);
    error DebtOutstanding(uint256 debtWeth);
    error NotMatured(uint256 expiry);
    error NotBalletController();
    error UsdcOutstanding(uint256 outstandingUsdc);
    error UsdcDebtUnreadable(uint256 lockId);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address implementation_, address vault_) {
        if (implementation_ == address(0) || implementation_.code.length == 0) revert NoImplementation();
        if (vault_ == address(0) || vault_.code.length == 0) revert NoVault();
        owner = BALLET;
        implementation = implementation_;
        vault = vault_;
    }

    /// @notice Ballet administers the contract. Only the two accounts validate deeds.
    function controller() external pure returns (address) {
        return BALLET;
    }

    /// @notice Ballet's minting-rights control, read from the vault contract's own
    ///         owner — independent of any ERC-721 ownerOf() answer.
    function balletControlsMintingRights() public view returns (bool) {
        if (vault == address(0) || vault.code.length == 0 || block.chainid != 1) return false;
        try IAuthorityController(vault).owner() returns (address vaultOwner) {
            return vaultOwner == BALLET;
        } catch {
            return false;
        }
    }

    /// @notice One-time recorder for the drawdown bridge's debt records.
    function setRecorder(address recorder_) external onlyOwner {
        if (
            recorder_.code.length == 0 || recorder != address(0)
                || IFacilityRecorder(recorder_).authority() != address(this)
        ) revert InvalidState();
        provider = IFacilityRecorder(recorder_).provider();
        if (provider == address(0) || debtWeth() != 0) revert InvalidState();
        recorder = recorder_;
        emit RecorderSet(recorder_);
    }

    /// @notice Ballet may replace the recorder while no drawdown has ever been
    ///         recorded (drawnWeth == 0) and both the outgoing and incoming
    ///         providers owe no WETH debt. Once a draw is recorded the recorder
    ///         is fixed. Both recorders must also answer
    ///         outstandingByLock(whaleLockId) with zero when a lock is bound,
    ///         so a seeded or misconfigured USDC obligation cannot be orphaned
    ///         by the swap. This is the recovery path if a wired recorder turns
    ///         out to be unusable before any financing.
    function replaceRecorder(address recorder_) external onlyOwner {
        address current = recorder;
        if (current == address(0) || drawnWeth != 0 || debtWeth() != 0) revert InvalidState();
        if (recorder_.code.length == 0 || IFacilityRecorder(recorder_).authority() != address(this)) {
            revert InvalidState();
        }
        address newProvider = IFacilityRecorder(recorder_).provider();
        if (newProvider == address(0) || IFacilityDebt(WETH_DEBT).balanceOf(newProvider) != 0) {
            revert InvalidState();
        }
        uint256 lockId = whaleLockId;
        if (lockId != 0) {
            _requireNoRecorderDebt(current, lockId);
            _requireNoRecorderDebt(recorder_, lockId);
        }
        recorder = recorder_;
        provider = newProvider;
        emit RecorderSet(recorder_);
    }

    /// @notice Ballet may set the shared facility cap only while no draw has
    ///         been recorded. The cap can never pass the deed's 630 ETH combined
    ///         face, so every recorded draw stays covered by the deed.
    function setFacilityCap(uint256 newCap) external onlyOwner {
        if (drawnWeth != 0) revert InvalidState();
        if (newCap == 0) revert ZeroAmount();
        if (newCap > DEED_VALUE_ETH) revert CapAboveCeiling(newCap, DEED_VALUE_ETH);
        emit FacilityCapSet(facilityCapWeth, newCap);
        facilityCapWeth = newCap;
    }

    /// Revocation invalidates all approvals. After binding it permanently stops new draws.
    function setImplementationApproval(address impl, bool approved) external onlyOwner {
        if (impl != implementation || (approved && (impl.code.length == 0 || locked || deedHash != 0))) {
            revert ImplementationNotApproved(impl);
        }
        approvedImplementations[impl] = approved;
        approvedCodeHash = approved ? impl.codehash : bytes32(0);
        ++approvalEpoch;
        emit ImplementationApproval(impl, approved, approvedCodeHash, approvalEpoch);
    }

    function _approved() private view returns (bool) {
        return block.chainid == 1 && approvedImplementations[implementation] && implementation.code.length != 0
            && implementation.codehash == approvedCodeHash;
    }

    function _requireApproved() private view {
        if (!_approved()) revert ImplementationNotApproved(implementation);
    }

    function setAuthority(uint256 tokenId) external onlyOwner {
        _requireApproved();
        if (deedHash != 0 || authoritySet[tokenId]) revert InvalidState();
        if (tokenId != RIGHT_761 && tokenId != RIGHT_871) revert UnknownRight();
        _requireUnminted(tokenId);
        address account = IAuthorityRegistry(REGISTRY).account(implementation, ZERO_SALT, 1, NFT, tokenId);
        if (account.code.length == 0) revert AccountNotDeployed(tokenId, account);
        try IAuthorityAccount(account).token() returns (uint256 chainId, address collection, uint256 id) {
            if (chainId != 1 || collection != NFT || id != tokenId) {
                revert AccountBindingMismatch(tokenId, account);
            }
        } catch {
            revert AccountBindingMismatch(tokenId, account);
        }
        boundAccount[tokenId] = account;
        authoritySet[tokenId] = true;
        emit AuthoritySet(tokenId, account);
    }

    /// @notice Verify and adopt an actual WhaleVault lock holding exactly #761
    ///         and #871 (630 ETH face, active, 730 days or more). The vault's
    ///         face and the live oracle floor are recorded separately.
    function bindLock(uint256 whaleLockId_, bytes32 deedHash_) external onlyOwner {
        _requireApproved();
        if (!balletControlsMintingRights()) revert NotBalletController();
        if (locked || deedHash != 0 || whaleLockId_ == 0 || deedHash_ == bytes32(0)) revert InvalidState();
        _requireApproval(deedHash_, RIGHT_761);
        _requireApproval(deedHash_, RIGHT_871);
        if (boundAccount[RIGHT_761] == boundAccount[RIGHT_871] || debtWeth() != 0) revert InvalidState();
        if (!authoritySet[RIGHT_761] || !authoritySet[RIGHT_871]) revert NotBound(RIGHT_761);
        if (boundAccount[RIGHT_761].code.length == 0) revert AccountNotDeployed(RIGHT_761, boundAccount[RIGHT_761]);
        if (boundAccount[RIGHT_871].code.length == 0) revert AccountNotDeployed(RIGHT_871, boundAccount[RIGHT_871]);
        _requireUnminted(RIGHT_761);
        _requireUnminted(RIGHT_871);
        (uint256[] memory ids, uint256 face,,, uint256 lockExpiry, bool active,) =
            IAuthorityVault(vault).getLock(whaleLockId_);
        if (!active || ids.length != 2 || face != DEED_VALUE_ETH) revert VaultLockMismatch();
        bool has761 = ids[0] == RIGHT_761 || ids[1] == RIGHT_761;
        bool has871 = ids[0] == RIGHT_871 || ids[1] == RIGHT_871;
        if (!has761 || !has871) revert VaultLockMismatch();
        if (lockExpiry < block.timestamp + TERM) revert TermTooShort();
        uint256 floorEth = IAuthorityOracle(IAuthorityVault(vault).oracle()).getFloorPriceETH();
        if (floorEth == 0) revert OracleUnavailable();
        whaleLockId = whaleLockId_;
        deedHash = deedHash_;
        expiresAt = lockExpiry;
        lockedAt = block.timestamp;
        deedValueEth = face;
        oracleFloorEth = floorEth;
        locked = true;
        emit DeedLocked(whaleLockId_, deedHash_, lockExpiry, face);
    }

    /// A dedicated provider is required. The live token balance includes accrued
    /// interest, direct repayments and any other WETH debt on this account.
    function debtWeth() public view returns (uint256) {
        return provider == address(0) ? 0 : IFacilityDebt(WETH_DEBT).balanceOf(provider);
    }

    function recordDraw(uint256 amountWeth, uint256 beforeDebt) external {
        if (msg.sender != recorder) revert Unauthorized();
        if (!enforced(block.timestamp)) revert InvalidState();
        if (amountWeth == 0) revert ZeroAmount();
        uint256 afterDebt = debtWeth();
        if ((drawnWeth == 0 && beforeDebt != 0) || afterDebt <= beforeDebt) revert DebtMismatch();
        _matchDelta(afterDebt - beforeDebt, amountWeth);
        if (drawnWeth + amountWeth > facilityCapWeth) {
            revert FacilityExceeded(drawnWeth + amountWeth, facilityCapWeth);
        }
        drawnWeth += amountWeth;
        emit DrawRecorded(amountWeth, afterDebt);
    }

    // Repayment stays available after expiry or revocation.
    function recordRepay(uint256 amountWeth, uint256 beforeDebt) external {
        if (msg.sender != recorder) revert Unauthorized();
        if (!locked || drawnWeth == 0 || amountWeth == 0) revert InvalidState();
        uint256 afterDebt = debtWeth();
        if (afterDebt >= beforeDebt) revert DebtMismatch();
        _matchDelta(beforeDebt - afterDebt, amountWeth);
        emit RepayRecorded(amountWeth, afterDebt);
    }

    function _matchDelta(uint256 actual, uint256 amount) private pure {
        // Rounding of scaled variable debt. Never round the balance used at release.
        if ((actual > amount ? actual - amount : amount - actual) > 2) revert DebtMismatch();
    }

    function release() external onlyOwner {
        if (!locked) revert InvalidState();
        uint256 debt = debtWeth();
        if (debt != 0) revert DebtOutstanding(debt);
        // The release gate covers outstanding USDC principal as well as WETH
        // debt. With a recorder configured it fails closed: the recorder must
        // answer outstandingByLock(whaleLockId) with a full 32-byte word, and a
        // missing getter, revert or short answer blocks release. A deed-only
        // deployment that never wired a recorder has no facility debt at all
        // (recorder == 0 implies provider == 0, so debtWeth() is 0 and no draw
        // could ever be recorded), so its matured zero-debt release succeeds
        // instead of locking the rights forever. This never weakens the
        // configured-recorder path.
        address rec = recorder;
        if (rec != address(0)) {
            uint256 lockId = whaleLockId;
            if (lockId == 0) revert UsdcDebtUnreadable(lockId);
            _requireNoRecorderDebt(rec, lockId);
        } else if (drawnWeth != 0) {
            revert UsdcDebtUnreadable(whaleLockId);
        }
        if (block.timestamp < expiresAt) revert NotMatured(expiresAt);
        locked = false;
        emit Released(block.timestamp);
    }

    /// @dev A recorder must return a full 32-byte word; a revert or short
    ///      answer is unreadable and a nonzero answer is outstanding USDC.
    function _requireNoRecorderDebt(address rec, uint256 lockId) private view {
        (bool ok, bytes memory data) =
            rec.staticcall(abi.encodeWithSelector(IRecorderUsdcDebt.outstandingByLock.selector, lockId));
        if (!ok || data.length < 32) revert UsdcDebtUnreadable(lockId);
        uint256 usdcOutstanding = abi.decode(data, (uint256));
        if (usdcOutstanding != 0) revert UsdcOutstanding(usdcOutstanding);
    }

    function enforced(uint256 minExpiry) public view returns (bool) {
        if (!locked || !_approved() || block.timestamp >= expiresAt || expiresAt < minExpiry) return false;
        if (!boundAccountApproved(deedHash, RIGHT_761) || !boundAccountApproved(deedHash, RIGHT_871)) return false;
        if (!_unminted(RIGHT_761) || !_unminted(RIGHT_871)) return false;
        (uint256[] memory ids, uint256 face,,, uint256 expiry, bool active,) =
            IAuthorityVault(vault).getLock(whaleLockId);
        return active && expiry >= expiresAt && face == DEED_VALUE_ETH && ids.length == 2
            && ((ids[0] == RIGHT_761 && ids[1] == RIGHT_871) || (ids[0] == RIGHT_871 && ids[1] == RIGHT_761));
    }

    /// @notice True only when the approved deed binds exactly this lock: lockId
    ///         must be the bound whale lock, whose rights enforced() checks are
    ///         exactly #761 and #871. Any other lock is refused.
    function enforcedFor(uint256 lockId, uint256 minExpiry) external view returns (bool) {
        return lockId != 0 && lockId == whaleLockId && enforced(minExpiry);
    }

    function deedApprovalDigest(bytes32 deedId, uint256 tokenId) public view returns (bytes32) {
        if (tokenId != RIGHT_761 && tokenId != RIGHT_871) revert UnknownRight();
        if (!authoritySet[tokenId]) revert NotBound(tokenId);
        if (deedId == 0 || recorder == address(0)) revert InvalidState();
        bytes32 domain = keccak256(
            abi.encode(DOMAIN, keccak256("EWB Minting Rights"), keccak256("1"), block.chainid, address(this))
        );
        bytes32 body = keccak256(
            abi.encode(
                APPROVAL,
                deedId,
                tokenId,
                boundAccount[tokenId],
                implementation,
                approvedCodeHash,
                vault,
                recorder,
                provider,
                approvalEpoch
            )
        );
        return keccak256(abi.encodePacked(hex"1901", domain, body));
    }

    /// @notice Ballet's own on-chain deed approval: the controller calls this from
    ///         its wallet, so no off-chain signature is needed and only Ballet can
    ///         authorize a bound account's deed. Works for the unminted rights
    ///         without consulting ERC-721 ownerOf() for ownership.
    function approveDeedByController(bytes32 deedId, uint256 tokenId) external onlyOwner {
        _requireApproved();
        if (deedHash != 0 || deedId == bytes32(0)) revert InvalidState();
        if (tokenId != RIGHT_761 && tokenId != RIGHT_871) revert UnknownRight();
        if (!authoritySet[tokenId]) revert NotBound(tokenId);
        _requireUnminted(tokenId);
        if (!balletControlsMintingRights()) revert Unauthorized();
        if (balletApproved[deedId][tokenId]) revert InvalidState();
        balletApproved[deedId][tokenId] = true;
        emit AccountApproved(deedId, tokenId, boundAccount[tokenId], bytes32(0));
    }

    function approveDeedForBoundAccount(bytes32 deedId, uint256 tokenId, bytes calldata sig) external {
        _requireApproved();
        if (deedHash != 0 || sig.length == 0) revert InvalidState();
        bytes32 digest = deedApprovalDigest(deedId, tokenId);
        if (approvedDigest[deedId][tokenId] == digest) revert InvalidState();
        if (!verifySigner(tokenId, digest, sig)) revert InvalidBoundSignature(tokenId);
        signatures[deedId][tokenId] = sig;
        approvedDigest[deedId][tokenId] = digest;
        emit AccountApproved(deedId, tokenId, boundAccount[tokenId], digest);
    }

    function boundAccountApproved(bytes32 deedId, uint256 tokenId) public view returns (bool) {
        if (!_approved() || !balletControlsMintingRights()) return false;
        if (balletApproved[deedId][tokenId]) {
            return _unminted(tokenId) && _balletKeyActive(boundAccount[tokenId]);
        }
        if (approvedDigest[deedId][tokenId] == 0) return false;
        bytes32 digest = deedApprovalDigest(deedId, tokenId);
        return approvedDigest[deedId][tokenId] == digest && verifySigner(tokenId, digest, signatures[deedId][tokenId]);
    }

    /// @dev Ballet's approval only holds while the bound account still names
    ///      Ballet as its validation key on this authority and the role is not
    ///      revoked. A revoked role therefore ends every approval at once.
    function _balletKeyActive(address account) private view returns (bool) {
        if (account == address(0) || account.code.length == 0) return false;
        try IBoundDeedKey(account).deedSigner() returns (address signer) {
            if (signer != BALLET) return false;
        } catch {
            return false;
        }
        try IBoundDeedKey(account).deedAuthority() returns (address authority_) {
            if (authority_ != address(this)) return false;
        } catch {
            return false;
        }
        try IBoundDeedKey(account).deedSignerRevoked() returns (bool revoked) {
            return !revoked;
        } catch {
            return false;
        }
    }

    function _requireApproval(bytes32 deedId, uint256 tokenId) private view {
        if (!boundAccountApproved(deedId, tokenId)) revert MissingBoundAccountApproval(tokenId);
    }

    function verifySigner(uint256 tokenId, bytes32 digest, bytes memory signature) public view returns (bool) {
        address account = boundAccount[tokenId];
        if (!_approved() || !authoritySet[tokenId] || account.code.length == 0 || account == BALLET) return false;
        if (IAuthorityRegistry(REGISTRY).account(implementation, ZERO_SALT, 1, NFT, tokenId) != account) return false;
        try IAuthorityAccount(account).token() returns (uint256 chain, address collection, uint256 id) {
            if (chain != 1 || collection != NFT || id != tokenId) return false;
        } catch {
            return false;
        }
        try IAuthority1271(account).isValidSignature(digest, signature) returns (bytes4 magic) {
            return magic == ERC1271_MAGIC;
        } catch {
            return false;
        }
    }

    function lockState()
        external
        view
        returns (
            uint256 whaleLockId_,
            uint256 expiry,
            uint256 statedValueEth,
            uint256 oracleFloor,
            uint256 debt,
            uint256 drawn,
            bytes32 deed
        )
    {
        return (whaleLockId, expiresAt, deedValueEth, oracleFloorEth, debtWeth(), drawnWeth, deedHash);
    }

    function rightStatus(uint256 tokenId) external view returns (address account, bool bound) {
        return (boundAccount[tokenId], authoritySet[tokenId]);
    }

    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant AAVE_ORACLE = 0x54586bE62E3c3580375aE3723C145253060Ca0C2;
    address public constant A_WETH = 0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    uint256 public constant MIN_HEALTH_FACTOR = 2e18;

    struct PositionView {
        address provider;
        bool positionReadable;
        bool recorderSet;
        address delegationRecipient;
        uint256 actualCollateralBase;
        uint256 debtBase;
        uint256 availableBorrowsBase;
        uint256 healthFactor;
        uint256 outstandingDebtWeth;
        uint256 wethDelegation;
        uint256 wethPrice;
        uint256 calculatedCapacityWeth;
        uint256 authorizedDrawdownWeth;
        uint256 statedDeedValueEth;
        uint256 oracleFloor;
        bool financialHold;
        bool certified;
    }

    struct DeedView {
        address controller_;
        uint256 mintingRight;
        uint256 faceValuePerRight;
        uint256 combinedDeedValue;
        bytes32 deed;
        uint256 lockTerm;
        bool lockActive;
        bool dualApproved;
        uint256 facilityCap;
        bool bound;
        address account;
        uint256 oracleFloor;
        bool financialHold;
        bool certified;
    }

    /// @notice Read-only deed status for one bound right.
    function deedStatus(uint256 tokenId) external view returns (DeedView memory v) {
        v.controller_ = BALLET;
        v.mintingRight = tokenId;
        v.faceValuePerRight = PROPOSED_VALUE_ETH;
        v.combinedDeedValue = DEED_VALUE_ETH;
        v.deed = deedHash;
        v.lockTerm = TERM;
        v.lockActive = _vaultLockActive();
        v.dualApproved = _dualApproved(tokenId);
        v.facilityCap = facilityCapWeth;
        v.bound = authoritySet[tokenId] && boundAccount[tokenId] != address(0);
        v.account = boundAccount[tokenId];
        v.oracleFloor = oracleFloorEth;
        v.financialHold = true;
        v.certified = false;
    }

    function _dualApproved(uint256 tokenId) private view returns (bool) {
        if (deedHash == bytes32(0)) return false;
        return boundAccountApproved(deedHash, tokenId);
    }

    /// @notice Read-only position status from the actual Aave delegator. The
    ///         delegation is read to the recorder (the contract that calls
    ///         Aave's borrow), never to this authority. Calculated capacity is
    ///         Aave's borrowing room (available borrows and the 2.0 health
    ///         factor limit) in WETH; authorized drawdown is zero while the
    ///         facility is uncertified (Financial HOLD). Both bound accounts
    ///         share one facility (default 20 WETH, raiseable by Ballet before
    ///         any draw up to the 630 ETH deed face), so their reported credit
    ///         must not be added together.
    function positionStatus() external view returns (PositionView memory view_) {
        view_.provider = provider;
        view_.recorderSet = recorder != address(0);
        view_.delegationRecipient = recorder;
        view_.statedDeedValueEth = deedValueEth;
        view_.oracleFloor = oracleFloorEth;
        view_.financialHold = true;
        view_.certified = false;
        if (provider == address(0)) return view_;
        (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, uint256 hf) = _aavePosition(provider);
        view_.actualCollateralBase = collateral;
        view_.debtBase = debt;
        view_.availableBorrowsBase = available;
        view_.healthFactor = hf;
        uint256 price = _wethPrice();
        view_.wethPrice = price;
        view_.outstandingDebtWeth = _debtOf(provider);
        if (recorder != address(0)) view_.wethDelegation = _delegation(provider, recorder);
        if (price == 0 || collateral == 0) return view_;
        view_.positionReadable = true;
        uint256 maxDebt = (collateral * threshold * 1e18) / (10_000 * MIN_HEALTH_FACTOR);
        uint256 hfRoom = maxDebt > debt ? maxDebt - debt : 0;
        uint256 roomBase = available < hfRoom ? available : hfRoom;
        uint256 capacity = (roomBase * 1e18) / price;
        uint256 liquidity = _reserveLiquidity();
        if (liquidity < capacity) capacity = liquidity;
        view_.calculatedCapacityWeth = capacity;
        uint256 authorized = view_.wethDelegation < capacity ? view_.wethDelegation : capacity;
        uint256 remaining = facilityCapWeth > drawnWeth ? facilityCapWeth - drawnWeth : 0;
        if (remaining < authorized) authorized = remaining;
        view_.authorizedDrawdownWeth = view_.certified ? authorized : 0;
        return view_;
    }

    function _aavePosition(address who)
        private
        view
        returns (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, uint256 hf)
    {
        try IStatusPool(POOL).getUserAccountData(who) returns (
            uint256 c, uint256 d, uint256 a, uint256 t, uint256, uint256 h
        ) {
            return (c, d, a, t, h);
        } catch {
            return (0, 0, 0, 0, 0);
        }
    }

    function _wethPrice() private view returns (uint256) {
        try IStatusOracle(AAVE_ORACLE).getAssetPrice(WETH) returns (uint256 p) {
            return p;
        } catch {
            return 0;
        }
    }

    function _debtOf(address who) private view returns (uint256) {
        try IStatusToken(WETH_DEBT).balanceOf(who) returns (uint256 d) {
            return d;
        } catch {
            return 0;
        }
    }

    /// @dev Liquidity available to borrow is the underlying WETH the aToken
    ///         contract holds, not the aToken contract's own balance of aWETH.
    function _reserveLiquidity() private view returns (uint256) {
        try IStatusToken(WETH).balanceOf(A_WETH) returns (uint256 liq) {
            return liq;
        } catch {
            return 0;
        }
    }

    function _delegation(address from, address to) private view returns (uint256) {
        try IStatusToken(WETH_DEBT).borrowAllowance(from, to) returns (uint256 a) {
            return a;
        } catch {
            return 0;
        }
    }

    function _vaultLockActive() private view returns (bool) {
        if (!locked || whaleLockId == 0) return false;
        try IAuthorityVault(vault).getLock(whaleLockId) returns (
            uint256[] memory, uint256, uint256, uint256, uint256, bool active, string memory
        ) {
            return active;
        } catch {
            return false;
        }
    }

    function _unminted(uint256 id) private view returns (bool) {
        (bool ok, bytes memory reason) = NFT.staticcall(abi.encodeWithSignature("ownerOf(uint256)", id));
        return !ok
            && keccak256(reason)
                == keccak256(abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token"));
    }

    function _requireUnminted(uint256 tokenId) private view {
        if (!_unminted(tokenId)) revert RightMinted(tokenId);
    }
}
