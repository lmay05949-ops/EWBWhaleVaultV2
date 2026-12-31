// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IUnmintedDeedOracle {
    function getETHUSDPrice() external view returns (uint256);
}

interface IDeedAuthorityState {
    function locked() external view returns (bool);
}

interface IERC721Existence {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @notice Deed-only minting-rights vault for the unminted rights 761 and 871.
///         It records the 630 ETH declared deed (315 ETH per right) with a
///         730-day minimum commitment and leaves every existing vault untouched
///         — no tier is changed and no frozen vault is altered. Ownership is
///         never inferred: ownerOf is called only to require that the rights
///         are still unminted (an unminted token reverts with the collection's
///         own "nonexistent token" error, exactly as ERC-721 defines it).
///         Duplicate pledges are prevented: a right's tokenIdToLockId is written
///         once and never cleared, even after unlock.
contract EWBUnmintedRightsVault {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    uint256 public constant RIGHT_761 = 761;
    uint256 public constant RIGHT_871 = 871;
    uint256 public constant FACE_PER_RIGHT_ETH = 315 ether;
    uint256 public constant DEED_FACE_ETH = 630 ether;
    uint256 public constant MIN_TERM = 730 days;
    uint8 public constant DEED_TIER = 0;

    address public immutable oracle;
    address public deedAuthority;

    struct Lock {
        uint256[] tokenIds;
        uint256 faceValueETH;
        uint256 faceValueUSD;
        uint256 lockedAt;
        uint256 expiresAt;
        bool active;
        string purpose;
    }

    uint256 public lockCount;
    uint256 public totalLockedFaceETH;
    mapping(uint256 => Lock) private _locks;
    mapping(uint256 => uint256) public tokenIdToLockId;

    event DeedRightsLocked(
        uint256 indexed lockId, uint256[] tokenIds, uint256 faceETH, uint256 faceUSD, string purpose, uint256 expiresAt
    );
    event DeedRightsUnlocked(uint256 indexed lockId);
    event DeedAuthoritySet(address indexed authority);

    error NotOwner();
    error NoTokens();
    error WrongRights();
    error RightAlreadyLocked(uint256 tokenId);
    error RightMinted(uint256 tokenId);
    error UnknownOwnerFailure(uint256 tokenId);
    error TierNotAssigned(uint256 tokenId);
    error EmptyPurpose();
    error TermTooShort(uint256 expiresAt);
    error OracleUnavailable();
    error LockNotFound(uint256 lockId);
    error LockNotActive(uint256 lockId);
    error LockNotExpired(uint256 lockId, uint256 expiresAt);
    error AuthorityAlreadySet();
    error ZeroAddress();

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    constructor(address oracle_) {
        if (oracle_ == address(0) || oracle_.code.length == 0) revert OracleUnavailable();
        oracle = oracle_;
    }

    function owner() external pure returns (address) {
        return OWNER;
    }

    function controller() external pure returns (address) {
        return OWNER;
    }

    /// @notice Read-only pause state for the vault interface the deed credit
    ///         handshake reads. This vault has no pause switch, so it is false.
    function paused() external pure returns (bool) {
        return false;
    }

    function isMintingRightLocked(uint256 tokenId) public view returns (bool) {
        uint256 id = tokenIdToLockId[tokenId];
        return id != 0 && _locks[id].active;
    }

    /// @notice The deed rights are fixed to the EPIC tier (tier 0, 315 ETH per
    ///         right); every other token id is unassigned. This is what the
    ///         credit bridge reads to check the live tier floor.
    function tokenTiers(uint256 tokenId) external pure returns (uint8 tier, bool assigned) {
        if (tokenId == RIGHT_761 || tokenId == RIGHT_871) return (DEED_TIER, true);
        return (DEED_TIER, false);
    }

    /// @notice The face of the named deed rights in ETH and in USD at the
    ///         oracle's ETH/USD price. A view only: no lock is recorded and
    ///         nothing is reserved. This is the vault view EWBCreditBridge
    ///         reads on its tiered valuation path for a live lock.
    function calculateFaceValue(uint256[] calldata tokenIds) external view returns (uint256 faceETH, uint256 faceUSD) {
        if (tokenIds.length == 0) revert NoTokens();
        for (uint256 i = 0; i < tokenIds.length; i++) {
            uint256 id = tokenIds[i];
            if (id != RIGHT_761 && id != RIGHT_871) revert TierNotAssigned(id);
            faceETH += FACE_PER_RIGHT_ETH;
        }
        uint256 ethUsd = IUnmintedDeedOracle(oracle).getETHUSDPrice();
        if (ethUsd == 0) revert OracleUnavailable();
        faceUSD = (faceETH * ethUsd) / 1e18;
    }

    /// @notice One-time wiring to the deed authority so an unlock cannot bypass
    ///         the authority's expiry and zero-debt release.
    function setDeedAuthority(address authority_) external onlyOwner {
        if (deedAuthority != address(0)) revert AuthorityAlreadySet();
        if (authority_ == address(0) || authority_.code.length == 0) revert ZeroAddress();
        deedAuthority = authority_;
        emit DeedAuthoritySet(authority_);
    }

    /// @notice Lock the declared deed over exactly the unminted rights 761 and
    ///         871: 630 ETH face (315 ETH per right), expiry at least 730 days.
    function lockDeedRights(uint256[] calldata tokenIds, string calldata purpose, uint256 expiresAt)
        external
        onlyOwner
        returns (uint256 lockId)
    {
        if (tokenIds.length != 2) revert WrongRights();
        bool exact = (tokenIds[0] == RIGHT_761 && tokenIds[1] == RIGHT_871)
            || (tokenIds[0] == RIGHT_871 && tokenIds[1] == RIGHT_761);
        if (!exact) revert WrongRights();
        if (bytes(purpose).length == 0) revert EmptyPurpose();
        if (expiresAt < block.timestamp + MIN_TERM) revert TermTooShort(expiresAt);
        if (tokenIdToLockId[RIGHT_761] != 0 || tokenIdToLockId[RIGHT_871] != 0) {
            revert RightAlreadyLocked(RIGHT_761);
        }
        _requireUnminted(RIGHT_761);
        _requireUnminted(RIGHT_871);

        uint256 ethUsd = IUnmintedDeedOracle(oracle).getETHUSDPrice();
        if (ethUsd == 0) revert OracleUnavailable();

        lockId = ++lockCount;
        Lock storage lock = _locks[lockId];
        lock.tokenIds.push(tokenIds[0]);
        lock.tokenIds.push(tokenIds[1]);
        lock.faceValueETH = DEED_FACE_ETH;
        lock.faceValueUSD = (DEED_FACE_ETH * ethUsd) / 1e18;
        lock.lockedAt = block.timestamp;
        lock.expiresAt = expiresAt;
        lock.active = true;
        lock.purpose = purpose;
        tokenIdToLockId[RIGHT_761] = lockId;
        tokenIdToLockId[RIGHT_871] = lockId;
        totalLockedFaceETH += DEED_FACE_ETH;

        emit DeedRightsLocked(lockId, tokenIds, DEED_FACE_ETH, lock.faceValueUSD, purpose, expiresAt);
    }

    /// @notice Unlock only after the recorded expiry and once the wired deed
    ///         authority is no longer locked (its release already requires zero
    ///         debt). The tokenIdToLockId links stay, so a right cannot be
    ///         pledged a second time.
    function unlockDeedRights(uint256 lockId) external onlyOwner {
        Lock storage lock = _locks[lockId];
        if (lock.lockedAt == 0) revert LockNotFound(lockId);
        if (!lock.active) revert LockNotActive(lockId);
        if (block.timestamp < lock.expiresAt) revert LockNotExpired(lockId, lock.expiresAt);
        if (deedAuthority != address(0) && IDeedAuthorityState(deedAuthority).locked()) {
            revert LockNotExpired(lockId, lock.expiresAt);
        }
        lock.active = false;
        totalLockedFaceETH -= lock.faceValueETH;
        emit DeedRightsUnlocked(lockId);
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
        return
            (
                lock.tokenIds,
                lock.faceValueETH,
                lock.faceValueUSD,
                lock.lockedAt,
                lock.expiresAt,
                lock.active,
                lock.purpose
            );
    }

    /// @dev Never treats ownerOf as ownership: only the exact ERC-721
    ///      "nonexistent token" revert proves the right is unminted.
    function _requireUnminted(uint256 tokenId) private view {
        (bool ok, bytes memory reason) =
            COLLECTION.staticcall(abi.encodeWithSelector(IERC721Existence.ownerOf.selector, tokenId));
        if (ok) revert RightMinted(tokenId);
        if (
            keccak256(reason)
                != keccak256(abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token"))
        ) revert UnknownOwnerFailure(tokenId);
    }
}
