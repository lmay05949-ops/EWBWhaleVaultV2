// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IAtomicSupplyLeg {
    function totalSupply() external view returns (uint256);
    function backingAddress() external view returns (address);
}

/// @title UsdcEscrowLeg
/// @notice Leg B of the two-sided escrow: the contract that holds the USDC
///         reserve for the Atomic token. It is immutable and non-proxy: no
///         delegatecall, no selfdestruct, no upgrade, no third-party
///         beneficiary. Its only move is `release`, by the owner and to the
///         owner's own wallet, and a release can never take the reserve: the
///         escrow must keep the Atomic token's whole supply at 1 unit = 1 USDC.
///
/// @dev The Atomic token's address is set once by the owner
///      (`setBackingToken`); until it is set, a release reverts
///      `BackingTokenNotSet`. `reserveUsdc()` reads the token's
///      `totalSupply()` (18 decimals) and rounds it up to USDC base units at
///      `1e12` units per USDC; a failed read reverts `ReserveUnavailable`,
///      never zero. `release` reverts `ReserveProtected` when the remaining
///      balance would fall below that reserve, so USDC cannot be withdrawn
///      while the tokens that it backs are outstanding; only the surplus above
///      the reserve can leave. It does not mint, does not approve, does not
///      call Circle, does not read the vault or the layer, and moves no other
///      asset. The balance it holds is read live (`usdcBalance`); a failed
///      read reverts `Unavailable`, never zero.
contract UsdcEscrowLeg {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint256 public constant UNITS_PER_USDC = 1e12;

    /// @notice The Atomic token whose 1:1 reserve this escrow holds; set once.
    address public backingToken;

    event Released(address indexed to, uint256 amountUsdc);
    event BackingTokenSet(address indexed token);

    error NotOwner();
    error ZeroAmount();
    error AboveEscrowBalance(uint256 amountUsdc, uint256 balanceUsdc);
    error TransferFailed();
    error Unavailable();
    error InvalidAddress();
    error BackingTokenAlreadySet();
    error BackingTokenNotSet();
    error ReserveUnavailable();
    error ReserveProtected(uint256 remainingUsdc, uint256 reserveUsdc);

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    /// @notice Link the Atomic token once, by the owner. Required before any
    ///         release: the reserve is read from the token's totalSupply().
    function setBackingToken(address token_) external onlyOwner {
        if (backingToken != address(0)) revert BackingTokenAlreadySet();
        if (token_ == address(0) || token_.code.length == 0) revert InvalidAddress();
        if (IAtomicSupplyLeg(token_).backingAddress() != address(this)) revert InvalidAddress();
        backingToken = token_;
        emit BackingTokenSet(token_);
    }

    /// @notice The USDC the escrow must keep for the Atomic token: its whole
    ///         supply at 1 unit = 1 USDC, rounded up. Reverts
    ///         `BackingTokenNotSet` before the link, and `ReserveUnavailable`
    ///         when the supply cannot be read, never zero.
    function reserveUsdc() public view returns (uint256) {
        address token = backingToken;
        if (token == address(0)) revert BackingTokenNotSet();
        (bool ok, bytes memory data) = token.staticcall(
            abi.encodeWithSelector(IAtomicSupplyLeg.totalSupply.selector)
        );
        if (!ok || data.length < 32) revert ReserveUnavailable();
        uint256 supply = abi.decode(data, (uint256));
        if (supply == 0) return 0;
        return (supply + UNITS_PER_USDC - 1) / UNITS_PER_USDC;
    }

    /// @notice The live USDC at this escrow, 6 decimals.
    function usdcBalance() public view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IUsdcEscrow.balanceOf.selector, address(this))
        );
        if (!ok || data.length < 32) revert Unavailable();
        return abi.decode(data, (uint256));
    }

    /// @notice Release USDC to the owner wallet only, never anywhere else,
    ///         and never below the Atomic token's reserve.
    function release(uint256 amountUsdc) external onlyOwner {
        if (amountUsdc == 0) revert ZeroAmount();
        uint256 balance = usdcBalance();
        if (amountUsdc > balance) revert AboveEscrowBalance(amountUsdc, balance);
        uint256 reserve = reserveUsdc();
        if (balance - amountUsdc < reserve) {
            revert ReserveProtected(balance - amountUsdc, reserve);
        }
        (bool ok, bytes memory data) = USDC.call(
            abi.encodeWithSelector(IUsdcEscrow.transfer.selector, OWNER, amountUsdc)
        );
        if (!ok || data.length < 32 || !abi.decode(data, (bool))) revert TransferFailed();
        emit Released(OWNER, amountUsdc);
    }
}

interface IUsdcEscrow {
    function balanceOf(address account) external view returns (uint256);

    function transfer(address to, uint256 amount) external returns (bool);
}
