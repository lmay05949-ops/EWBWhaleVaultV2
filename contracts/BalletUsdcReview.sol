// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "./UsdcEscrowLeg.sol";

/// Read-only arithmetic for a verified UsdcEscrowLeg. Does not authenticate bytecode,
/// simulate transfers, establish credit or treat an unlinked balance as available.
contract BalletUsdcReview {
    function review(UsdcEscrowLeg escrow)
        external
        view
        returns (address token, uint256 balance, uint256 requiredReserve, uint256 surplus, uint256 shortfall)
    {
        require(block.chainid == 1 && escrow.OWNER() == 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf, "network/owner");
        address usdc = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
        require(escrow.USDC() == usdc, "USDC");
        token = escrow.backingToken();
        require(token.code.length != 0 && IAtomicSupplyLeg(token).backingAddress() == address(escrow), "link");
        balance = IUsdcEscrow(usdc).balanceOf(address(escrow));
        requiredReserve = escrow.reserveUsdc();
        uint256 supply = IAtomicSupplyLeg(token).totalSupply();
        require(requiredReserve == supply / 1e12 + (supply % 1e12 == 0 ? 0 : 1), "reserve");
        if (balance >= requiredReserve) surplus = balance - requiredReserve;
        else shortfall = requiredReserve - balance;
    }
}
