// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IAaveDebtTokenLock {
    function balanceOf(address account) external view returns (uint256);
}

interface IAaveDebtLinkedPolicy {
    function locked(address account) external view returns (bool);
}

interface IERC6551RegistryLock {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address account);
}

interface IERC721OwnerLock {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @notice ERC-6551 account used by the Aave debt-linked lock. It is the same
///         ERC-6551 account shape as EWBTokenBoundAccount, with one difference:
///         while the policy marks it locked, `execute` and ERC-6551 signer
///         validation are refused. Aave liquidation does not call `execute`, so
///         Aave can still seize the account's aTokens.
contract AaveDebtLinkedAccount {
    IAaveDebtLinkedPolicy public immutable policy;
    uint256 public state;

    error Locked();
    error NotOwner();
    error OnlyCall();

    constructor() {
        policy = IAaveDebtLinkedPolicy(msg.sender);
    }

    receive() external payable {}

    function token() public view returns (uint256 chainId, address tokenContract, uint256 tokenId) {
        bytes memory footer = new bytes(0x60);
        assembly {
            extcodecopy(address(), add(footer, 0x20), 0x4d, 0x60)
        }
        return abi.decode(footer, (uint256, address, uint256));
    }

    function owner() public view returns (address) {
        (uint256 chainId, address tokenContract, uint256 tokenId) = token();
        if (chainId != block.chainid || tokenContract == address(0)) return address(0);
        return IERC721OwnerLock(tokenContract).ownerOf(tokenId);
    }

    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory result)
    {
        if (policy.locked(address(this))) revert Locked();
        if (operation != 0 || msg.sender != owner()) revert NotOwner();

        unchecked {
            ++state;
        }

        bool ok;
        (ok, result) = to.call{value: value}(data);
        if (!ok) {
            assembly {
                revert(add(result, 32), mload(result))
            }
        }
    }

    function isValidSigner(address signer, bytes calldata) external view returns (bytes4) {
        if (policy.locked(address(this)) || signer == address(0) || signer != owner()) {
            return bytes4(0);
        }
        return 0x523e3260; // IERC6551Account.isValidSigner magic value
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7 // ERC-165
            || interfaceId == 0x6faff5f1 // IERC6551Account
            || interfaceId == 0x51945447; // IERC6551Executable
    }
}

/// @notice Aave debt-linked ERC-6551 lock. It creates one ERC-6551 account per
///         token ID and blocks that account's `execute` while the lock is active.
///         Release requires both the 365-day term to have expired and the actual
///         Aave variable USDC debt balance of the account to be zero. The lock
///         never moves collateral and never calls Aave, so Aave's own liquidation
///         rights are preserved.
contract EWBAaveDebtLinkedLock is IAaveDebtLinkedPolicy {
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;

    uint256 public constant TERM = 365 days;

    address public immutable owner;
    address public immutable accountImplementation;

    mapping(uint256 => address) public accountOf;
    mapping(address => uint256) public tokenIdOf;
    mapping(address => bool) private _locked;
    mapping(address => uint256) public lockedAt;
    mapping(address => uint256) public expiresAt;

    event AccountCreated(uint256 indexed tokenId, address indexed account);
    event Locked(uint256 indexed tokenId, address indexed account, uint256 expiresAt);
    event Released(uint256 indexed tokenId, address indexed account, uint256 timestamp);

    error NotOwner();
    error ZeroAddress();
    error AccountExists(uint256 tokenId);
    error AccountNotFound(uint256 tokenId);
    error AlreadyLocked(address account);
    error NotLocked(address account);
    error LockNotExpired(uint256 expiresAt);
    error DebtOutstanding(address account, uint256 debt);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address owner_) {
        if (owner_ == address(0)) revert ZeroAddress();
        owner = owner_;
        accountImplementation = address(new AaveDebtLinkedAccount());
    }

    function createAccount(uint256 tokenId) external onlyOwner returns (address account) {
        if (accountOf[tokenId] != address(0)) revert AccountExists(tokenId);
        account = IERC6551RegistryLock(REGISTRY).createAccount(
            accountImplementation, bytes32(0), 1, COLLECTION, tokenId
        );
        accountOf[tokenId] = account;
        tokenIdOf[account] = tokenId;
        emit AccountCreated(tokenId, account);
    }

    function lock(uint256 tokenId) external onlyOwner {
        address account = accountOf[tokenId];
        if (account == address(0)) revert AccountNotFound(tokenId);
        if (_locked[account]) revert AlreadyLocked(account);

        _locked[account] = true;
        lockedAt[account] = block.timestamp;
        expiresAt[account] = block.timestamp + TERM;
        emit Locked(tokenId, account, expiresAt[account]);
    }

    function locked(address account) external view returns (bool) {
        return _locked[account];
    }

    function debtOf(address account) public view returns (uint256) {
        return IAaveDebtTokenLock(USDC_DEBT).balanceOf(account);
    }

    function release(uint256 tokenId) external onlyOwner {
        address account = accountOf[tokenId];
        if (account == address(0)) revert AccountNotFound(tokenId);
        if (!_locked[account]) revert NotLocked(account);
        if (block.timestamp < expiresAt[account]) {
            revert LockNotExpired(expiresAt[account]);
        }
        uint256 debt = debtOf(account);
        if (debt != 0) revert DebtOutstanding(account, debt);

        _locked[account] = false;
        emit Released(tokenId, account, block.timestamp);
    }

    function canRelease(uint256 tokenId) external view returns (bool) {
        address account = accountOf[tokenId];
        if (account == address(0) || !_locked[account]) return false;
        return block.timestamp >= expiresAt[account] && debtOf(account) == 0;
    }
}
