// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @title ForkUsdcGorilla
/// @notice The dedicated layer ERC-20 for the wallet's Coins tab: one fixed
///         supply, minted once in the constructor to the owner wallet
///         `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, standard
///         `name()`, `symbol()`, `decimals()` (18), `totalSupply()`,
///         `balanceOf()` and `allowance()`. No owner, no mint, no burn, no
///         proxy, no delegatecall, no selfdestruct, no setter.
///
/// @dev Backing, read and never assumed:
///      - **Two-sided escrow.** A transfer or transferFrom reverts while the
///        USDC escrow (`UsdcEscrowLeg`) does not cover the whole supply at
///        1 unit = 1 USDC (`usdcBalance * 1e12 >= totalSupply`) or while the
///        agreed lock does not read confirmed
///        (`SelectiveLayerPull.lockConfirmed(lockId)`). A failed read
///        reverts, never reads as zero.
///      - **This is the layer token, not the dollar.** Mainnet USDC
///        `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` stays the actual
///        redeemable asset; nothing here redeems, swaps or sends USDC, and no
///        redemption path is wired.
///      - **Its own address.** This token is deployed from this source; the
///        fork-VM address `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` is a
///        CREATE collision from the fork test and is never read as this
///        token's Mainnet address.
///      - Not compiled, not deployed until the fork run; nothing signed.
contract ForkUsdcGorilla {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;

    uint8 public constant DECIMALS = 18;
    uint8 public constant USDC_DECIMALS = 6;
    uint256 public constant UNITS_PER_USDC = 1e12;

    string public name;
    string public symbol;
    uint256 public immutable totalSupply;
    address public immutable escrow;
    address public immutable layer;
    address public immutable atomic;
    uint256 public immutable lockId;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    error NotOwner();
    error InvalidAddress();
    error NotAContract(address target);
    error EmptyNameOrSymbol();
    error ZeroAmount();
    error LockNotConfirmed(uint256 lockId);
    error BackingShort(uint256 escrowUsdc, uint256 supplyUnits);
    error BackingUnavailable();
    error InsufficientBalance(uint256 balance, uint256 amount);
    error InsufficientAllowance(uint256 allowed, uint256 amount);
    error TransferToZero();

    /// @param name_   the token name shown in the wallet (owner-supplied)
    /// @param symbol_ the ticker shown in the wallet (owner-supplied)
    /// @param escrow_ the USDC escrow leg whose balance is the 1:1 backing
    /// @param layer_  the selective layer whose confirmed lock is the gate
    /// @param atomic_ the AtomicErc6551Token whose own backing read must hold
    /// @param lockId_ the confirmed lock this token is backed by
    constructor(
        string memory name_,
        string memory symbol_,
        address escrow_,
        address layer_,
        address atomic_,
        uint256 lockId_
    ) {
        if (msg.sender != OWNER) revert NotOwner();
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) {
            revert EmptyNameOrSymbol();
        }
        if (escrow_ == address(0) || layer_ == address(0) || atomic_ == address(0)) {
            revert InvalidAddress();
        }
        if (escrow_.code.length == 0) revert NotAContract(escrow_);
        if (layer_.code.length == 0) revert NotAContract(layer_);
        if (atomic_.code.length == 0) revert NotAContract(atomic_);
        if (lockId_ == 0) revert InvalidAddress();
        if (!ISelectiveLayer(layer_).lockConfirmed(lockId_)) {
            revert LockNotConfirmed(lockId_);
        }

        uint256 usdcUnits = IEscrowUsdc(escrow_).usdcBalance();
        if (usdcUnits == 0) revert ZeroAmount();
        uint256 supply = usdcUnits * UNITS_PER_USDC;
        if (supply == 0) revert ZeroAmount();

        (bool ok, bytes memory data) = atomic_.staticcall(
            abi.encodeWithSignature("fullyBacked()")
        );
        if (!ok || data.length < 32 || !abi.decode(data, (bool))) {
            revert BackingShort(usdcUnits, supply);
        }

        name = name_;
        symbol = symbol_;
        escrow = escrow_;
        layer = layer_;
        atomic = atomic_;
        lockId = lockId_;
        totalSupply = supply;
        balanceOf[OWNER] = supply;
        emit Transfer(address(0), OWNER, supply);
    }

    function decimals() external pure returns (uint8) {
        return DECIMALS;
    }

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

    function transferFrom(address from, address to, uint256 amount)
        external
        returns (bool)
    {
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

    /// @notice The live backing in slice units: the escrow's USDC at 1 unit
    ///         = 1 USDC. A failed read reverts, never zero.
    function backingUnits() public view returns (uint256) {
        uint256 usdcUnits = IEscrowUsdc(escrow).usdcBalance();
        return usdcUnits * UNITS_PER_USDC;
    }

    /// @notice Both legs, as a read: the escrow covers the supply and the
    ///         agreed lock reads confirmed.
    function fullyBacked() external view returns (bool) {
        if (!ISelectiveLayer(layer).lockConfirmed(lockId)) return false;
        return backingUnits() >= totalSupply;
    }

    function _transfer(address from, address to, uint256 amount) private {
        uint256 balance = balanceOf[from];
        if (balance < amount) revert InsufficientBalance(balance, amount);
        balanceOf[from] = balance - amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }

    function _requireBacked() private view {
        if (!ISelectiveLayer(layer).lockConfirmed(lockId)) {
            revert LockNotConfirmed(lockId);
        }
        uint256 units = backingUnits();
        if (units < totalSupply) revert BackingShort(units, totalSupply);
        (bool ok, bytes memory data) = atomic.staticcall(
            abi.encodeWithSignature("fullyBacked()")
        );
        if (!ok || data.length < 32 || !abi.decode(data, (bool))) {
            revert BackingShort(units, totalSupply);
        }
    }
}

interface IEscrowUsdc {
    function usdcBalance() external view returns (uint256);
}

interface ISelectiveLayer {
    function lockConfirmed(uint256 lockId) external view returns (bool);
}
