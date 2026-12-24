// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
interface RevolvingVm {
function chainId(uint256) external;
function etch(address,bytes calldata) external;
function startPrank(address) external;
function stopPrank() external;
function prank(address) external;
function expectRevert() external;
function warp(uint256) external;
}
import "../contracts/EWBWholeSystemRevolvingFacility.sol";
import "../contracts/EWBWholeSystemCreditGate.sol";

contract RevolvingMockUSDC {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address a,uint256 n) external { balanceOf[a]+=n; }
    function approve(address a,uint256 n) external returns(bool) { allowance[msg.sender][a]=n; return true; }
    function transferFrom(address a,address b,uint256 n) external returns(bool) {
        allowance[a][msg.sender]-=n; balanceOf[a]-=n; balanceOf[b]+=n; return true;
    }
}
contract EWBWholeSystemRevolvingFacilityTest {
    RevolvingVm constant vm = RevolvingVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    function assertEq(uint256 a,uint256 b) internal pure { require(a == b,"assertEq"); }
    EWBWholeSystemRevolvingFacility f;
    EWBWholeSystemCreditGate gate;
    RevolvingMockUSDC t;
    address lender = address(0xBEEF);
    address owner = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    function setUp() public {
        vm.chainId(1);
        RevolvingMockUSDC impl = new RevolvingMockUSDC();
        vm.etch(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48,address(impl).code);
        t = RevolvingMockUSDC(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);
        f = new EWBWholeSystemRevolvingFacility(lender,keccak256("test schedule"),keccak256("test annex"),block.timestamp+730 days);
        gate = new EWBWholeSystemCreditGate(address(f),lender);
        t.mint(lender,500_000e6);
        vm.startPrank(lender);
        t.approve(address(f),type(uint256).max);
        f.accept(500_000e6);
        vm.stopPrank();
    }
    function testDrawRepayRedraw() public {
        vm.startPrank(owner);
        f.drawdown(10_000e6);
        assertEq(t.balanceOf(owner),10_000e6);
        assertEq(gate.available(),490_000e6);
        t.approve(address(f),10_000e6);
        f.repay(10_000e6);
        assertEq(f.outstanding(),0);
        assertEq(gate.available(),500_000e6);
        f.drawdown(10_000e6);
        assertEq(f.outstanding(),10_000e6);
        vm.stopPrank();
    }
    function testUnauthorizedDraw() public {
        vm.expectRevert();
        f.drawdown(10_000e6);
    }
    function testSuspendedDraw() public {
        vm.prank(lender); f.suspend();
        vm.prank(owner); vm.expectRevert(); f.drawdown(10_000e6);
    }
    function testExpiredDraw() public {
        vm.warp(f.expiresAt());
        vm.prank(owner); vm.expectRevert(); f.drawdown(10_000e6);
    }
}
