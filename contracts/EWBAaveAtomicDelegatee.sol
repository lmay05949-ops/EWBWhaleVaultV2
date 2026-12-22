// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "./EWBDrawdownDelegatee.sol";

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
        require(block.chainid == 1, "Wrong chain");
        require(tokenId == 4283 || tokenId == 5919 || tokenId == 6037 || tokenId == 6234, "Ineligible token");
        require(IERC721OwnerLock(COLLECTION).ownerOf(tokenId) == owner, "NFT owner mismatch");
        if (accountOf[tokenId] != address(0)) revert AccountExists(tokenId);
        account = IERC6551RegistryLock(REGISTRY).createAccount(
            accountImplementation, bytes32(0), 1, COLLECTION, tokenId
        );
        accountOf[tokenId] = account;
        tokenIdOf[account] = tokenId;
        emit AccountCreated(tokenId, account);
    }

    function lock(uint256 tokenId) external onlyOwner {
        require(IERC721OwnerLock(COLLECTION).ownerOf(tokenId) == owner, "NFT owner mismatch");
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

        (, uint256 allDebt, , , , ) = IDelegateePool(0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2).getUserAccountData(account);
        require(allDebt == 0, "Other Aave debt outstanding");
        _locked[account] = false;
        emit Released(tokenId, account, block.timestamp);
    }

    function canRelease(uint256 tokenId) external view returns (bool) {
        address account = accountOf[tokenId];
        if (account == address(0) || !_locked[account]) return false;
        (, uint256 allDebt, , , , ) = IDelegateePool(0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2).getUserAccountData(account);
        return block.timestamp >= expiresAt[account] && debtOf(account) == 0 && allDebt == 0;
    }
}


// Source prototype: one fixed draw, one fixed recipient, one fixed token-bound
// delegator. No external funded-delegator or legal deed-enforcement claim.
contract EWBAaveAtomicDelegatee {
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    uint256 public constant borrowCap = 10_000e6;
    uint256 public constant repaymentReserve = 0;
    uint256 public constant MIN_HEALTH_FACTOR = 1.5e18;
    address public immutable owner;
    address public immutable recipient;
    EWBAaveDebtLinkedLock public immutable debtLock;
    uint256 public immutable tokenId;
    address public immutable account;
    bool public drawn;

    event Drawn(address indexed account, address indexed recipient, uint256 amount, uint256 healthFactor);

    constructor(EWBAaveDebtLinkedLock lock_, uint256 tokenId_) {
        require(block.chainid == 1, "Wrong chain");
        require(address(lock_).code.length != 0 && lock_.owner() == msg.sender, "Lock owner mismatch");
        require(tokenId_ == 4283 || tokenId_ == 5919 || tokenId_ == 6037 || tokenId_ == 6234, "Ineligible token");
        address bound = lock_.accountOf(tokenId_);
        require(bound.code.length != 0, "Missing account");
        owner = msg.sender;
        recipient = msg.sender;
        debtLock = lock_;
        tokenId = tokenId_;
        account = bound;
    }

    // Outstanding variable debt including interest, not an internal principal estimate.
    function totalOutstanding() external view returns (uint256) {
        return IDelegateeDebtToken(USDC_DEBT).balanceOf(account);
    }

    // Single lifetime draw; any failing check reverts borrowing AND payout.
    function borrowAndForward() external {
        require(msg.sender == owner, "Not owner");
        require(!drawn, "Already drawn");
        _checkLock();
        _checkFunding();
        _draw();
    }

    function _checkLock() private view {
        require(debtLock.accountOf(tokenId) == account && debtLock.locked(account), "Lock missing");
        require(debtLock.expiresAt(account) > block.timestamp, "Lock expired");
        require(IERC721OwnerLock(debtLock.COLLECTION()).ownerOf(tokenId) == owner, "NFT owner mismatch");
        require(address(AaveDebtLinkedAccount(payable(account)).policy()) == address(debtLock), "Policy mismatch");
        (uint256 chain, address collection, uint256 id) = AaveDebtLinkedAccount(payable(account)).token();
        require(chain == 1 && collection == debtLock.COLLECTION() && id == tokenId, "Token mismatch");
    }

    function _checkFunding() private view {
        IDelegateeDebtToken debt = IDelegateeDebtToken(USDC_DEBT);
        require(debt.balanceOf(account) == 0, "Existing USDC debt");
        (uint256 collateral, uint256 allDebt, , , , uint256 beforeHF) =
            IDelegateePool(POOL).getUserAccountData(account);
        require(collateral > 0 && allDebt == 0 && beforeHF >= MIN_HEALTH_FACTOR, "Collateral/debt gate");
        require(debt.borrowAllowance(account, address(this)) >= borrowCap, "Delegation missing");
    }

    function _draw() private {
        IDelegateeDebtToken debt = IDelegateeDebtToken(USDC_DEBT);
        IDelegateeToken usdc = IDelegateeToken(USDC);
        uint256 start = usdc.balanceOf(address(this));
        uint256 recipientStart = usdc.balanceOf(recipient);
        drawn = true;
        IDelegateePool(POOL).borrow(USDC, borrowCap, 2, 0, account);
        (, , , , , uint256 afterHF) = IDelegateePool(POOL).getUserAccountData(account);
        require(afterHF >= MIN_HEALTH_FACTOR && debt.balanceOf(account) > 0, "Post-borrow gate");
        require(usdc.balanceOf(address(this)) == start + borrowCap, "Borrow receipt mismatch");
        require(usdc.transfer(recipient, borrowCap), "Transfer failed");
        require(usdc.balanceOf(recipient) == recipientStart + borrowCap, "Payout mismatch");
        require(usdc.balanceOf(address(this)) == start, "Residual mismatch");
        emit Drawn(account, recipient, borrowCap, afterHF);
    }
}
