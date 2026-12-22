// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IAaveDebtTokenLock {
    function balanceOf(address account) external view returns (uint256);
}

interface IAaveDebtLinkedPolicy {
    function locked(address account) external view returns (bool);
    function delegatee() external view returns (address);
    function maxBorrowAllowance() external view returns (uint256);
    function collateralToken() external view returns (address);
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
    function transferFrom(address from, address to, uint256 tokenId) external;
}

interface IAavePoolDebtLockView {
    function getUserAccountData(address user)
        external
        view
        returns (
            uint256 totalCollateralBase,
            uint256 totalDebtBase,
            uint256 availableBorrowsBase,
            uint256 currentLiquidationThreshold,
            uint256 ltv,
            uint256 healthFactor
        );
}

interface IERC20BalanceLock {
    function balanceOf(address account) external view returns (uint256);
}

interface IVariableDebtAllowanceLock {
    function borrowAllowance(address fromUser, address toUser)
        external
        view
        returns (uint256);
}

/// @notice ERC-6551 account used by the Aave debt-linked lock. It is the same
///         ERC-6551 account shape as EWBTokenBoundAccount, with three
///         differences: while the policy marks it locked, `execute` and
///         ERC-6551 signer validation are refused; a non-zero approval of
///         the collateral aToken is refused so no external spender can pull
///         the collateral; and credit delegation may only name the policy's
///         delegatee, up to its recorded allowance cap. Aave liquidation does
///         not call `execute`, so Aave can still seize the account's aTokens.
contract AaveDebtLinkedAccount {
    IAaveDebtLinkedPolicy public immutable policy;
    uint256 public state;

    bytes4 private constant APPROVE_SELECTOR = 0x095ea7b3;

    error Locked();
    error NotOwner();
    error OnlyCall();
    error InvalidCalldata();
    error CollateralApprovalNotAllowed();
    error UnauthorizedDelegatee(address delegatee, address allowed);
    error DelegationAboveCap(uint256 amount, uint256 cap);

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

        _guardCall(to, data);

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

    /// @dev Keep the collateral aToken free of allowances and credit
    ///      delegation limited to the configured delegatee and cap. These
    ///      calls are the only way this account can grant either allowance,
    ///      because only the account itself can call them.
    function _guardCall(address to, bytes calldata data) private view {
        if (data.length < 4) return;
        uint256 selectorWord;
        assembly {
            selectorWord := calldataload(data.offset)
        }
        bytes4 selector = bytes4(uint32(selectorWord >> 224));
        if (selector == APPROVE_SELECTOR && to == policy.collateralToken()) {
            if (data.length < 68) revert InvalidCalldata();
            uint256 amount;
            assembly {
                amount := calldataload(add(data.offset, 36))
            }
            if (amount != 0) revert CollateralApprovalNotAllowed();
        } else if (selector == bytes4(keccak256("approveDelegation(address,uint256)"))) {
            if (data.length < 68) revert InvalidCalldata();
            uint256 delegateeWord;
            uint256 amount;
            assembly {
                delegateeWord := calldataload(add(data.offset, 4))
                amount := calldataload(add(data.offset, 36))
            }
            address target = address(uint160(delegateeWord));
            address allowed = policy.delegatee();
            if (target != allowed) revert UnauthorizedDelegatee(target, allowed);
            uint256 cap = policy.maxBorrowAllowance();
            if (amount > cap) revert DelegationAboveCap(amount, cap);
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

/// @notice Aave debt-linked ERC-6551 lock. It creates one ERC-6551 account
///         per token ID and blocks that account's `execute` while the lock is
///         active. The controlled order is: fund Aave collateral, set credit
///         delegation to the one configured delegatee, lock, draw, repay, then
///         release. Release requires the selected term (365 or 730 days) to
///         have expired, the NFT ownership recorded at locking to be
///         unchanged, every Aave liability (not only the USDC variable debt)
///         to be zero, and the account's collateral aToken balance not to
///         have fallen below its locked balance. The lock never moves
///         collateral and never calls Aave state-changing functions, so
///         Aave's own liquidation rights are preserved.
contract EWBAaveDebtLinkedLock is IAaveDebtLinkedPolicy {
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;

    uint256 public constant TERM_365 = 365 days;
    uint256 public constant TERM_730 = 730 days;

    address public immutable owner;
    uint256 public immutable term;
    address public immutable delegatee;
    uint256 public immutable maxBorrowAllowance;
    address public immutable collateralToken;
    address public immutable accountImplementation;

    mapping(uint256 => address) public accountOf;
    mapping(address => uint256) public tokenIdOf;
    mapping(address => bool) private _locked;
    mapping(address => uint256) public lockedAt;
    mapping(address => uint256) public expiresAt;
    mapping(address => address) public ownerAtLock;
    mapping(address => uint256) public collateralAtLock;
    mapping(address => uint256) public delegationAtLock;

    event AccountCreated(uint256 indexed tokenId, address indexed account);
    event Locked(uint256 indexed tokenId, address indexed account, uint256 expiresAt);
    event Released(uint256 indexed tokenId, address indexed account, uint256 timestamp);

    error NotOwner();
    error ZeroAddress();
    error ZeroAmount();
    error InvalidTerm(uint256 term);
    error AccountExists(uint256 tokenId);
    error AccountNotFound(uint256 tokenId);
    error AccountNotDeployed(uint256 tokenId, address account);
    error AlreadyLocked(address account);
    error NotLocked(address account);
    error LockNotExpired(uint256 expiresAt);
    error DebtOutstanding(address account, uint256 debt);
    error TokenNotHeldByOwner(address holder);
    error NoCollateral(address account);
    error DebtAtLock(address account, uint256 debt);
    error DelegationMissing(address account, address delegatee);
    error DelegationAboveCap(uint256 allowance, uint256 cap);
    error OwnerChanged(address account, address expected, address actual);
    error CollateralMoved(address account, uint256 balance, uint256 required);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(
        address owner_,
        uint256 term_,
        address delegatee_,
        uint256 maxBorrowAllowance_,
        address collateralToken_
    ) {
        if (
            owner_ == address(0) || delegatee_ == address(0)
                || collateralToken_ == address(0)
        ) revert ZeroAddress();
        if (term_ != TERM_365 && term_ != TERM_730) revert InvalidTerm(term_);
        if (maxBorrowAllowance_ == 0) revert ZeroAmount();

        owner = owner_;
        term = term_;
        delegatee = delegatee_;
        maxBorrowAllowance = maxBorrowAllowance_;
        collateralToken = collateralToken_;
        accountImplementation = address(new AaveDebtLinkedAccount());
    }

    function createAccount(uint256 tokenId) external onlyOwner returns (address account) {
        if (accountOf[tokenId] != address(0)) revert AccountExists(tokenId);
        account = IERC6551RegistryLock(REGISTRY).createAccount(
            accountImplementation, bytes32(0), 1, COLLECTION, tokenId
        );
        if (account == address(0) || account.code.length == 0) {
            revert AccountNotDeployed(tokenId, account);
        }
        accountOf[tokenId] = account;
        tokenIdOf[account] = tokenId;
        emit AccountCreated(tokenId, account);
    }

    /// @notice Lock a funded, delegated, debt-free account. The NFT must be
    ///         held by this contract's owner, Aave must record collateral,
    ///         total debt must be zero, and the USDC variable-debt credit
    ///         delegation to the configured delegatee must be non-zero and
    ///         within the recorded cap.
    function lock(uint256 tokenId) external onlyOwner {
        address account = accountOf[tokenId];
        if (account == address(0)) revert AccountNotFound(tokenId);
        if (_locked[account]) revert AlreadyLocked(account);

        address holder = IERC721OwnerLock(COLLECTION).ownerOf(tokenId);
        if (holder != owner) revert TokenNotHeldByOwner(holder);

        uint256 totalDebt = totalDebtOf(account);
        if (totalDebt != 0) revert DebtAtLock(account, totalDebt);

        uint256 collateral = IERC20BalanceLock(collateralToken).balanceOf(account);
        if (collateral == 0) revert NoCollateral(account);

        uint256 delegation =
            IVariableDebtAllowanceLock(USDC_DEBT).borrowAllowance(account, delegatee);
        if (delegation == 0) revert DelegationMissing(account, delegatee);
        if (delegation > maxBorrowAllowance) {
            revert DelegationAboveCap(delegation, maxBorrowAllowance);
        }

        _locked[account] = true;
        lockedAt[account] = block.timestamp;
        expiresAt[account] = block.timestamp + term;
        ownerAtLock[account] = holder;
        collateralAtLock[account] = collateral;
        delegationAtLock[account] = delegation;
        emit Locked(tokenId, account, expiresAt[account]);
    }

    function locked(address account) external view returns (bool) {
        return _locked[account];
    }

    function debtOf(address account) public view returns (uint256) {
        return IAaveDebtTokenLock(USDC_DEBT).balanceOf(account);
    }

    /// @notice Every Aave liability on the account, across all reserves and
    ///         rate modes, as Aave itself reports it.
    function totalDebtOf(address account) public view returns (uint256 totalDebtBase) {
        (, totalDebtBase,,,,) = IAavePoolDebtLockView(POOL).getUserAccountData(account);
    }

    function release(uint256 tokenId) external onlyOwner {
        address account = accountOf[tokenId];
        if (account == address(0)) revert AccountNotFound(tokenId);
        if (!_locked[account]) revert NotLocked(account);
        if (block.timestamp < expiresAt[account]) {
            revert LockNotExpired(expiresAt[account]);
        }

        address expectedOwner = ownerAtLock[account];
        address holder = IERC721OwnerLock(COLLECTION).ownerOf(tokenId);
        if (holder != expectedOwner) revert OwnerChanged(account, expectedOwner, holder);

        uint256 totalDebt = totalDebtOf(account);
        if (totalDebt != 0) revert DebtOutstanding(account, totalDebt);
        uint256 debt = debtOf(account);
        if (debt != 0) revert DebtOutstanding(account, debt);

        uint256 delegation =
            IVariableDebtAllowanceLock(USDC_DEBT).borrowAllowance(account, delegatee);
        uint256 delegationLimit = delegationAtLock[account];
        if (delegation > delegationLimit) {
            revert DelegationAboveCap(delegation, delegationLimit);
        }

        uint256 collateral = IERC20BalanceLock(collateralToken).balanceOf(account);
        uint256 required = collateralAtLock[account];
        if (collateral < required) revert CollateralMoved(account, collateral, required);

        _locked[account] = false;
        emit Released(tokenId, account, block.timestamp);
    }

    function canRelease(uint256 tokenId) external view returns (bool) {
        address account = accountOf[tokenId];
        if (account == address(0) || !_locked[account]) return false;
        if (block.timestamp < expiresAt[account]) return false;
        if (IERC721OwnerLock(COLLECTION).ownerOf(tokenId) != ownerAtLock[account]) {
            return false;
        }
        if (totalDebtOf(account) != 0) return false;
        if (debtOf(account) != 0) return false;
        if (
            IVariableDebtAllowanceLock(USDC_DEBT).borrowAllowance(account, delegatee)
                > delegationAtLock[account]
        ) return false;
        return IERC20BalanceLock(collateralToken).balanceOf(account)
            >= collateralAtLock[account];
    }
}
