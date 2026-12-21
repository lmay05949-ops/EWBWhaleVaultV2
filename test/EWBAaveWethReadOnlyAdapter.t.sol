// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "forge-std/Test.sol";
import "../contracts/EWBAaveWethReadOnlyAdapter.sol";

contract MockEWBDebt {
    function UNDERLYING_ASSET_ADDRESS() external pure returns (address) {
        return 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    }
    function borrowAllowance(address, address) external pure returns (uint256) { return 3 ether; }
    function balanceOf(address) external pure returns (uint256) { return 1 ether; }
}

contract EWBAaveWethReadOnlyAdapterTest is Test {
    EWBAaveWethReadOnlyAdapter adapter;
    function setUp() public {
        vm.chainId(1);
        adapter = new EWBAaveWethReadOnlyAdapter();
    }
    function testDefaults() public {
        assertEq(adapter.delegator(), address(0));
        assertEq(adapter.variableDebtToken(), address(0));
        assertFalse(adapter.borrowingEnabled());
    }
    function testUnconfiguredRead() public {
        vm.expectRevert(EWBAaveWethReadOnlyAdapter.Unconfigured.selector);
        adapter.delegationSnapshot(address(this));
    }
    function testUnauthorizedConfiguration() public {
        vm.prank(address(123));
        vm.expectRevert(EWBAaveWethReadOnlyAdapter.Unauthorized.selector);
        adapter.configure(address(123), address(0));
    }
    function testBorrowAlwaysDisabled() public {
        adapter.configure(address(this), address(new MockEWBDebt()));
        vm.expectRevert(EWBAaveWethReadOnlyAdapter.BorrowingDisabled.selector);
        adapter.borrow(1 ether);
    }
    function testSnapshot() public {
        adapter.configure(address(this), address(new MockEWBDebt()));
        (uint256 allowance, uint256 debt) = adapter.delegationSnapshot(address(this));
        assertEq(allowance, 3 ether);
        assertEq(debt, 1 ether);
    }
    function testRejectNonContract() public {
        vm.expectRevert(EWBAaveWethReadOnlyAdapter.InvalidDebtToken.selector);
        adapter.configure(address(this), address(123));
    }
}
