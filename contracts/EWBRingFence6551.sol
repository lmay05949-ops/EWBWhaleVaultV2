// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBRingFence6551
/// @notice The ring-fence around Vault 2: each locked token gets an ERC-6551
///         token-bound account from the canonical registry, and the face locked
///         across all of them cannot exceed the 630 ETH ring-fence.
///
/// @dev Read this before anything else:
///      - the ERC-6551 registry is the standard's own, at
///        0x000000006551c19487814612e58FE06813775758 — it is called, not
///        redeployed (EIP-6551, "Registry");
///      - the two tokens are **arguments**, not constants: nothing here hardcodes
///        a token ID, so writing 636 and 640 down is the owner's call, not this
///        contract's (EWB-Lock-Adapter excludes that pair in its own scripts and
///        docs, and that exclusion still stands on the other branch);
///      - Vault 2 `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` is recorded as
///        a constant and is **not read or changed**: a tie to the vault's own
///        state needs a read of its `lockCount()` and tier set, which this
///        contract does not do;
///      - a seizure is a flag on this fence's record, as on EWBLendPool.seize:
///        it is not custody and it moves no token.
interface IERC6551Registry {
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

interface IERC6551Token {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

contract EWBRingFence6551 {
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant VAULT_V2 = 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;
    uint256 public constant CHAIN_ID = 1;
    uint256 public constant RING_FENCE_FACE_ETH = 630 ether;

    struct RingLock {
        address account;
        address tokenContract;
        uint256 tokenId;
        uint128 faceETH;
        uint64 lockedAt;
        uint64 expiresAt;
        bool seized;
        bool released;
    }

    address public immutable accountImplementation;
    address public immutable owner;
    bytes32 public immutable salt;

    mapping(address => mapping(uint256 => RingLock)) private _locks;
    uint256 public lockedFaceETH;
    uint256 public lockCount;

    event Locked(
        address indexed tokenContract,
        uint256 indexed tokenId,
        address account,
        uint256 faceETH,
        uint256 expiresAt
    );
    event Released(address indexed tokenContract, uint256 indexed tokenId);
    event Seized(address indexed tokenContract, uint256 indexed tokenId, uint256 faceETH);
    event LockedReturned(
        address indexed tokenContract,
        uint256 indexed tokenId,
        address to,
        uint256 amountETH
    );
    event ETHReceived(address indexed from, uint256 amountETH);

    /// @notice ETH enters the fence only up to the locked face: the lock tokens
    ///         are the only source, and ETH from anywhere else reverts.
    receive() external payable {
        uint256 balance = address(this).balance + msg.value;
        if (balance > lockedFaceETH) revert NotLockBacked(balance, lockedFaceETH);
        emit ETHReceived(msg.sender, msg.value);
    }

    /// @notice Return one lock's ETH to the holder, once: the wallet that holds
    ///         the token receives ETH equal to the lock's value, and it cannot be
    ///         sent anywhere else. ETH only: no WETH, and no USDC is held here.
    function withdrawLock(address tokenContract, uint256 tokenId) external {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt == 0) revert NotLocked(tokenContract, tokenId);
        if (r.released) revert AlreadyReleased();
        if (r.seized) revert LienIsSeized();
        if (msg.sender != _ownerOf(tokenContract, tokenId)) revert NotOwner();

        uint256 amount = r.faceETH;
        if (address(this).balance < amount) {
            revert NotLockBacked(address(this).balance, lockedFaceETH);
        }

        r.released = true;
        lockedFaceETH -= amount;
        --lockCount;

        // The lock's value, in ETH, to the holder's wallet — msg.sender only.
        bool ok;
        assembly {
            ok := call(gas(), caller(), amount, 0, 0, 0, 0)
        }
        if (!ok) revert TransferFailed();

        emit LockedReturned(tokenContract, tokenId, msg.sender, amount);
    }

    /// @notice The ETH this fence may hold: the locked face, never more.
    function backedETH() external view returns (uint256) {
        uint256 balance = address(this).balance;
        return balance < lockedFaceETH ? balance : lockedFaceETH;
    }

    /// @notice ETH held above the locked face: 0 while the rule holds.
    function unbackedETH() external view returns (uint256) {
        return address(this).balance > lockedFaceETH
            ? address(this).balance - lockedFaceETH
            : 0;
    }

    function _ownerOf(address tokenContract, uint256 tokenId) private view returns (address) {
        (bool ok, bytes memory result) =
            tokenContract.staticcall(abi.encodeWithSelector(0x6352211e, tokenId));
        if (!ok || result.length < 32) return address(0);
        return abi.decode(result, (address));
    }

    error NotOwner();
    error AlreadyLocked(address tokenContract, uint256 tokenId);
    error NotLocked(address tokenContract, uint256 tokenId);
    error ZeroFace();
    error ExpiryInPast();
    error AboveRingFence(uint256 total, uint256 cap);
    error NotBound(address account);
    error NotDue(uint256 dueAt);
    error AlreadySeized();
    error LienIsSeized();
    error AlreadyReleased();
    error NotLockBacked(uint256 balance, uint256 lockedFace);
    error TransferFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address accountImplementation_, address owner_, bytes32 salt_) {
        accountImplementation = accountImplementation_;
        owner = owner_;
        salt = salt_;
    }

    /// @notice Lock a token: create its ERC-6551 account, read back that the
    ///         account is bound to this token, and record the face.
    function lock(
        address tokenContract,
        uint256 tokenId,
        uint128 faceETH,
        uint64 expiresAt
    ) external onlyOwner returns (address account) {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt != 0) revert AlreadyLocked(tokenContract, tokenId);
        if (faceETH == 0) revert ZeroFace();
        if (expiresAt <= block.timestamp) revert ExpiryInPast();
        if (lockedFaceETH + faceETH > RING_FENCE_FACE_ETH) {
            revert AboveRingFence(lockedFaceETH + faceETH, RING_FENCE_FACE_ETH);
        }

        account = IERC6551Registry(REGISTRY).createAccount(
            accountImplementation, salt, CHAIN_ID, tokenContract, tokenId
        );

        // The account must answer with this token: the constant footer is
        // authoritative, so a mismatch is refused rather than recorded.
        if (account.code.length != 0) {
            (uint256 cid, address tc, uint256 tid) = IERC6551Token(account).token();
            if (cid != CHAIN_ID || tc != tokenContract || tid != tokenId) {
                revert NotBound(account);
            }
        }

        r.account = account;
        r.tokenContract = tokenContract;
        r.tokenId = tokenId;
        r.faceETH = faceETH;
        r.lockedAt = uint64(block.timestamp);
        r.expiresAt = expiresAt;

        lockedFaceETH += faceETH;
        ++lockCount;
        emit Locked(tokenContract, tokenId, account, faceETH, expiresAt);
    }

    /// @notice Release a lock that carries no seizure.
    function release(address tokenContract, uint256 tokenId) external onlyOwner {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt == 0) revert NotLocked(tokenContract, tokenId);
        if (r.released) revert AlreadyReleased();
        if (r.seized) revert LienIsSeized();

        r.released = true;
        r.seized = false;
        lockedFaceETH -= r.faceETH;
        --lockCount;
        emit Released(tokenContract, tokenId);
    }

    /// @notice Seize the lien, past its term, once only. A flag, not custody.
    function seize(address tokenContract, uint256 tokenId) external onlyOwner {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt == 0) revert NotLocked(tokenContract, tokenId);
        if (r.released) revert AlreadyReleased();
        if (block.timestamp < r.expiresAt) revert NotDue(r.expiresAt);
        if (r.seized) revert AlreadySeized();

        r.seized = true;
        emit Seized(tokenContract, tokenId, r.faceETH);
    }

    function vault() external pure returns (address) {
        return VAULT_V2;
    }

    function lockOf(address tokenContract, uint256 tokenId)
        external
        view
        returns (address account, uint256 faceETH, uint256 expiresAt, bool seized)
    {
        RingLock storage r = _locks[tokenContract][tokenId];
        return (r.account, r.faceETH, r.expiresAt, r.seized);
    }

    function accountOf(address tokenContract, uint256 tokenId) external view returns (address) {
        return IERC6551Registry(REGISTRY).account(
            accountImplementation, salt, CHAIN_ID, tokenContract, tokenId
        );
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7;
    }
}
