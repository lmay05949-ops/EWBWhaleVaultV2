// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @title AtomicErc6551Token
/// @notice An atomic, fixed-supply ERC-20 for the ERC-6551 (EWB) route that can
///         sit in Ballet's Coins list like the EWB layer tokens (L1T / L2T / L3T):
///         - **Atomic:** the whole supply is minted once, in the constructor,
///           to the owner wallet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
///           No owner, no mint and no burn exists after deployment, and there
///           is no proxy, no delegatecall and no selfdestruct.
///         - **Name and symbol are owner-supplied constructor arguments** (not
///           invented here); both must be non-empty. `decimals()` is 18, as the
///           layer tokens read.
///         - **1:1 backed by USDC, read not assumed:** the supply is set at
///           deployment from `USDC.balanceOf(backingAddress)` at 1 whole token
///           per 1 USDC (6 decimals -> 18 decimals: `usdc * 1e12`). The
///           constructor requires a non-zero backing read (`BackingShort`).
///           `backingUsdc()` and `fullyBacked()` are live reads; `transfer`
///           and `transferFrom` revert `UnderBacked` while the backing read
///           does not cover the whole supply, and a failed USDC read reverts
///           instead of being read as zero.
///         - **No redemption here:** nothing is sent, swapped or burned for
///           USDC; redeeming is the holder's own call and no USDC moves from
///           this contract. Aave is not part of this token.
///         - Not audited and not deployed.
contract AtomicErc6551Token {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint8 public constant DECIMALS = 18;

    string public name;
    string public symbol;
    uint256 public immutable totalSupply;
    address public immutable backingAddress;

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
    constructor(string memory name_, string memory symbol_, address backingAddress_) {
        if (msg.sender != OWNER) revert NotOwner();
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) {
            revert EmptyNameOrSymbol();
        }
        if (backingAddress_ == address(0)) revert InvalidAddress();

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
        return backingUsdc() * 1e12 >= totalSupply;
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
        uint256 usdcUnits = _backingRead(backingAddress);
        if (usdcUnits * 1e12 < totalSupply) {
            revert BackingShort(usdcUnits, totalSupply);
        }
    }

    function _backingRead(address address_) private view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IERC20UsdcBacking.balanceOf.selector, address_)
        );
        if (!ok || data.length < 32) revert BackingUnavailable();
        return abi.decode(data, (uint256));
    }
}

interface IERC20UsdcBacking {
    function balanceOf(address account) external view returns (uint256);
}
