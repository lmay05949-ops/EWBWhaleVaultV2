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
///        it is not custody and it moves no token until the owner settles it to
///        the configured seizure recipient;
///      - ETH paid out by withdrawLock, release and settleSeizure is paid only
///        out of `accountedETH`, the ETH received through receive(). Forced ETH
///        (selfdestruct, coinbase) is not withdrawable collateral;
///      - withdrawLock and release pay the ERC-6551 account recorded at lock,
///        not the holder's EOA: the intended recipient of the lock's ETH is the
///        token-bound account (AAVE-6551-PATH.md), and the holder moves it out
///        of the account with execute(wallet, amount, "", 0);
///      - the holder is recorded at lock and gated on that stored holder, so a
///        token contract that later stops answering ownerOf cannot strand the
///        lock.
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
        address holder;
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

    /// @notice The recipient of a settled seizure. Set explicitly by the owner;
    ///         no address is assumed to be Circle-authorised until recorded.
    address public seizureRecipient;

    mapping(address => mapping(uint256 => RingLock)) private _locks;
    uint256 public lockedFaceETH;
    uint256 public accountedETH;
    uint256 public lockCount;
    bool private _entered;

    event Locked(
        address indexed tokenContract,
        uint256 indexed tokenId,
        address account,
        uint256 faceETH,
        uint256 expiresAt
    );
    event Released(address indexed tokenContract, uint256 indexed tokenId);
    event Seized(address indexed tokenContract, uint256 indexed tokenId, uint256 faceETH);
    event SeizedSettled(
        address indexed tokenContract,
        uint256 indexed tokenId,
        address to,
        uint256 amountETH
    );
    event SeizureRecipientSet(address indexed previousRecipient, address indexed newRecipient);
    event LockedReturned(
        address indexed tokenContract,
        uint256 indexed tokenId,
        address to,
        uint256 amountETH
    );
    event ETHReceived(address indexed from, uint256 amountETH);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier nonReentrant() {
        if (_entered) revert Reentrant();
        _entered = true;
        _;
        _entered = false;
    }

    /// @notice ETH enters the fence only up to the locked face: the lock tokens
    ///         are the only source. Only this ETH is tracked as accountedETH and
    ///         only accountedETH can be paid out.
    receive() external payable {
        uint256 next = accountedETH + msg.value;
        if (next > lockedFaceETH) revert NotLockBacked(next, lockedFaceETH);
        accountedETH = next;
        emit ETHReceived(msg.sender, msg.value);
    }

    /// @notice Name the recipient a settled seizure pays. Owner only; a zero
    ///         recipient is refused, so a seizure cannot pay an unverified zero.
    function setSeizureRecipient(address recipient) external onlyOwner {
        if (recipient == address(0)) revert ZeroRecipient();
        emit SeizureRecipientSet(seizureRecipient, recipient);
        seizureRecipient = recipient;
    }

    /// @notice Return one lock's ETH to its ERC-6551 account, once. The holder
    ///         recorded at lock calls it; the ETH goes to the token-bound
    ///         account, never to an arbitrary address.
    function withdrawLock(address tokenContract, uint256 tokenId) external nonReentrant {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt == 0) revert NotLocked(tokenContract, tokenId);
        if (r.released) revert AlreadyReleased();
        if (r.seized) revert LienIsSeized();
        if (msg.sender != r.holder) revert NotOwner();

        _pay(r, tokenContract, tokenId, r.account);
    }

    /// @notice Release a lock that carries no seizure, paying its ETH to the
    ///         ERC-6551 account and reducing lockedFaceETH and accountedETH in
    ///         the same call. Nothing is left stranded in the fence.
    function release(address tokenContract, uint256 tokenId) external onlyOwner nonReentrant {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt == 0) revert NotLocked(tokenContract, tokenId);
        if (r.released) revert AlreadyReleased();
        if (r.seized) revert LienIsSeized();

        _pay(r, tokenContract, tokenId, r.account);
        emit Released(tokenContract, tokenId);
    }

    /// @notice Settle a seizure: pay the lock's ETH once to the configured
    ///         seizure recipient and update the accounting in the same call.
    function settleSeizure(address tokenContract, uint256 tokenId) external onlyOwner nonReentrant {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt == 0) revert NotLocked(tokenContract, tokenId);
        if (r.released) revert AlreadyReleased();
        if (!r.seized) revert NotSeized();
        address recipient = seizureRecipient;
        if (recipient == address(0)) revert ZeroRecipient();

        _pay(r, tokenContract, tokenId, recipient);
        emit SeizedSettled(tokenContract, tokenId, recipient, r.faceETH);
    }

    /// @notice The ETH this fence may hold: min(accounted ETH, locked face,
    ///         raw balance), never the raw balance alone.
    function backedETH() public view returns (uint256) {
        uint256 balance = address(this).balance;
        uint256 backed = accountedETH < lockedFaceETH ? accountedETH : lockedFaceETH;
        return balance < backed ? balance : backed;
    }

    /// @notice ETH held above the backed amount: forced ETH and any excess
    ///         received, which is never paid out as a lock's face.
    function unbackedETH() external view returns (uint256) {
        uint256 backed = backedETH();
        return address(this).balance > backed ? address(this).balance - backed : 0;
    }

    function _ownerOf(address tokenContract, uint256 tokenId) private view returns (address) {
        (bool ok, bytes memory result) =
            tokenContract.staticcall(abi.encodeWithSelector(0x6352211e, tokenId));
        if (!ok || result.length < 32) return address(0);
        return abi.decode(result, (address));
    }

    function _pay(
        RingLock storage r,
        address tokenContract,
        uint256 tokenId,
        address to
    ) private {
        if (to == address(0)) revert ZeroRecipient();
        uint256 amount = r.faceETH;
        if (accountedETH < amount || address(this).balance < amount) {
            revert NotLockBacked(address(this).balance, accountedETH);
        }

        r.released = true;
        lockedFaceETH -= amount;
        accountedETH -= amount;
        --lockCount;

        bool ok;
        assembly {
            ok := call(gas(), to, amount, 0, 0, 0, 0)
        }
        if (!ok) revert TransferFailed();

        emit LockedReturned(tokenContract, tokenId, to, amount);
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
    error NotSeized();
    error LienIsSeized();
    error AlreadyReleased();
    error NotLockBacked(uint256 balance, uint256 lockedFace);
    error TransferFailed();
    error ZeroRecipient();
    error NoHolder();
    error NoAccount(address account);
    error Reentrant();

    constructor(address accountImplementation_, address owner_, bytes32 salt_) {
        accountImplementation = accountImplementation_;
        owner = owner_;
        salt = salt_;
    }

    /// @notice Lock a token: read its holder, create its ERC-6551 account with
    ///         the canonical registry, read back that the account is bound to
    ///         this token, and record the face.
    function lock(
        address tokenContract,
        uint256 tokenId,
        uint128 faceETH,
        uint64 expiresAt
    ) external onlyOwner nonReentrant returns (address account) {
        RingLock storage r = _locks[tokenContract][tokenId];
        if (r.lockedAt != 0) revert AlreadyLocked(tokenContract, tokenId);
        if (faceETH == 0) revert ZeroFace();
        if (expiresAt <= block.timestamp) revert ExpiryInPast();
        if (lockedFaceETH + faceETH > RING_FENCE_FACE_ETH) {
            revert AboveRingFence(lockedFaceETH + faceETH, RING_FENCE_FACE_ETH);
        }

        address holder = _ownerOf(tokenContract, tokenId);
        if (holder == address(0)) revert NoHolder();

        account = IERC6551Registry(REGISTRY).createAccount(
            accountImplementation, salt, CHAIN_ID, tokenContract, tokenId
        );
        if (account == address(0) || account.code.length == 0) revert NoAccount(account);

        // The account must answer with this token: the constant footer is
        // authoritative, so a mismatch is refused rather than recorded.
        (uint256 cid, address tc, uint256 tid) = IERC6551Token(account).token();
        if (cid != CHAIN_ID || tc != tokenContract || tid != tokenId) {
            revert NotBound(account);
        }

        r.account = account;
        r.holder = holder;
        r.tokenContract = tokenContract;
        r.tokenId = tokenId;
        r.faceETH = faceETH;
        r.lockedAt = uint64(block.timestamp);
        r.expiresAt = expiresAt;

        lockedFaceETH += faceETH;
        ++lockCount;
        emit Locked(tokenContract, tokenId, account, faceETH, expiresAt);
    }

    /// @notice Seize the lien, past its term, once only. A flag, not custody:
    ///         the ETH is paid only when settleSeizure is called.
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

    function holderOf(address tokenContract, uint256 tokenId) external view returns (address) {
        return _locks[tokenContract][tokenId].holder;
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
