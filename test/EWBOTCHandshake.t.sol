// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./EWBWholeSystemRevolvingFacility.t.sol";
/// @notice Tests existing facility acceptance and funding gates, not external OTC signatures.
contract EWBOTCHandshakeTest is EWBWholeSystemRevolvingFacilityTest {
    function testOTCUnacceptedSecurityBlocksDraw() public {
        EWBWholeSystemRevolvingFacility fresh = new EWBWholeSystemRevolvingFacility(lender,keccak256("test schedule"),keccak256("test annex"),block.timestamp+730 days);
        vm.prank(lender); t.approve(address(fresh),500_000e6);
        assertEq(fresh.available(),0);
        vm.expectRevert(); vm.prank(owner); fresh.drawdown(10_000e6);
    }
    function testOTCOnlyLenderCanApproveCredit() public {
        EWBWholeSystemRevolvingFacility fresh = new EWBWholeSystemRevolvingFacility(lender,keccak256("test schedule"),keccak256("test annex"),block.timestamp+730 days);
        vm.expectRevert(); vm.prank(owner); fresh.accept(500_000e6);
        vm.expectRevert(); vm.prank(lender); fresh.accept(500_001e6);
    }
    function testOTCSettlementRevocationBlocksDraw() public {
        vm.prank(lender); t.approve(address(f),0);
        assertEq(f.available(),0);
        vm.expectRevert(); vm.prank(owner); f.drawdown(10_000e6);
        assertEq(f.outstanding(),0);
    }
    function testOTCAllExistingGatesPass() public {
        vm.prank(owner); f.drawdown(10_000e6);
        assertEq(t.balanceOf(owner),10_000e6);
        assertEq(f.outstanding(),10_000e6);
        assertEq(f.available(),490_000e6);
    }
}
