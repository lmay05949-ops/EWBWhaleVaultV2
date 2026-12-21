// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @title UsdcEscrowLeg
/// @notice Leg B of the two-sided escrow: the contract that holds the USDC
///         backing for the locked rights. It is immutable and non-proxy: no
///         delegatecall, no selfdestruct, no upgrade, no setter, no
///         third-party beneficiary. Its only move is `release`, by the owner
///         and to the owner's own wallet, so no one else can drain it and
///         nothing can be sent anywhere else.
///
/// @dev It does not mint, does not approve, does not call Circle, does not
///      read the vault or the layer, and moves no other asset. The balance it
///      holds is read live (`usdcBalance`); a failed read reverts
///      `Unavailable`, never zero. Not compiled or deployed until the fork
///      run; nothing signed.
contract UsdcEscrowLeg {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;

    event Released(address indexed to, uint256 amountUsdc);

    error NotOwner();
    error ZeroAmount();
    error AboveEscrowBalance(uint256 amountUsdc, uint256 balanceUsdc);
    error TransferFailed();
    error Unavailable();

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    /// @notice The live USDC at this escrow, 6 decimals.
    function usdcBalance() public view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IUsdcEscrow.balanceOf.selector, address(this))
        );
        if (!ok || data.length < 32) revert Unavailable();
        return abi.decode(data, (uint256));
    }

    /// @notice Release USDC to the owner wallet only, never anywhere else.
    function release(uint256 amountUsdc) external onlyOwner {
        if (amountUsdc == 0) revert ZeroAmount();
        uint256 balance = usdcBalance();
        if (amountUsdc > balance) revert AboveEscrowBalance(amountUsdc, balance);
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
