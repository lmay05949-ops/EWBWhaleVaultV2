// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./EWBCollectiveLockGate.sol";
interface ICollectiveEscrow { function backingToken() external view returns(address); }
contract EWBCollectiveAtomicToken {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint8 public constant DECIMALS = 18;

    string public name;
    string public symbol;
    uint256 public immutable totalSupply;
    address public immutable backingAddress;
    EWBCollectiveLockGate public immutable collectiveGate;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    error NotOwner();
    error InvalidAddress();
    error EmptyNameOrSymbol();
    error ZeroSupply();
    error BackingShort(uint256 backingUsdc, uint256 supplyUnits);
    error BackingUnavailable();
    error InsufficientBalance(uint256 balance, uint256 amount);
    error InsufficientAllowance(uint256 allowed, uint256 amount);
    error TransferToZero();
    error TransferFromZero();

    /// @param name_   the token name shown in Ballet (owner-supplied)
    /// @param symbol_ the ticker shown in Ballet (owner-supplied)
    /// @param backingAddress_ the address whose USDC is the 1:1 backing
    constructor(string memory name_, string memory symbol_, address backingAddress_, address gate_) {
        if (msg.sender != OWNER) revert NotOwner();
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) {
            revert EmptyNameOrSymbol();
        }
        if (backingAddress_.code.length == 0 || gate_.code.length == 0) revert InvalidAddress();
        collectiveGate = EWBCollectiveLockGate(gate_);
        require(collectiveGate.confirmed(), "collective not locked");
        require(ICollectiveEscrow(backingAddress_).backingToken() == address(0), "escrow already linked");

        uint256 usdcUnits = _backingRead(backingAddress_);
        if (usdcUnits == 0) revert ZeroSupply();
        uint256 supply = usdcUnits * 1e12;
        if (supply == 0) revert ZeroSupply();

        name = name_;
        symbol = symbol_;
        backingAddress = backingAddress_;
        totalSupply = supply;
        balanceOf[OWNER] = supply;

        emit Transfer(address(0), OWNER, supply);
    }

    /// @notice 1:1 backed: transfers revert while the live USDC backing read
    ///         does not cover the whole supply. No USDC moves in this call.
    function transfer(address to, uint256 amount) external returns (bool) {
        if (to == address(0)) revert TransferToZero();
        _requireBacked();
        _transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert InvalidAddress();
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        if (from == address(0)) revert TransferFromZero();
        if (to == address(0)) revert TransferToZero();
        _requireBacked();
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount) revert InsufficientAllowance(allowed, amount);
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @notice ERC-20 decimals getter, as the layer tokens answer it (18).
    function decimals() external pure returns (uint8) {
        return DECIMALS;
    }

    /// @notice The USDC held at the backing address, read live (6 decimals).
    ///         A failed read reverts `BackingUnavailable`, never zero.
    function backingUsdc() public view returns (uint256) {
        return _backingRead(backingAddress);
    }

    /// @notice Whether the USDC backing covers the whole supply at 1 token = 1
    ///         USDC (USDC 6 decimals * 1e12 >= 18-decimal totalSupply).
    function fullyBacked() external view returns (bool) {
        return collectiveGate.confirmed() && ICollectiveEscrow(backingAddress).backingToken() == address(this) && backingUsdc() * 1e12 >= totalSupply;
    }

    // ── Internals ──────────────────────────────────────────────────────

    function _transfer(address from, address to, uint256 amount) private {
        uint256 balance = balanceOf[from];
        if (balance < amount) revert InsufficientBalance(balance, amount);
        balanceOf[from] = balance - amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }

    function _requireBacked() private view {
        require(collectiveGate.confirmed(), "collective not locked");
        require(ICollectiveEscrow(backingAddress).backingToken() == address(this), "escrow not linked");
        uint256 usdcUnits = _backingRead(backingAddress);
        if (usdcUnits * 1e12 < totalSupply) {
            revert BackingShort(usdcUnits, totalSupply);
        }
    }

    function _backingRead(address address_) private view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IERC20CollectiveUsdc.balanceOf.selector, address_)
        );
        if (!ok || data.length < 32) revert BackingUnavailable();
        return abi.decode(data, (uint256));
    }
}

interface IERC20CollectiveUsdc {
    function balanceOf(address account) external view returns (uint256);
}
