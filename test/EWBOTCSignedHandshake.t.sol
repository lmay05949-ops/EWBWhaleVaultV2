// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "../contracts/EWBOTCLendingFacility.sol";
import "./EWBWholeSystemRevolvingFacility.t.sol";
interface OTCVm {
 function addr(uint256) external returns(address);
 function sign(uint256,bytes32) external returns(uint8,bytes32,bytes32);
 function chainId(uint256) external;
 function etch(address,bytes calldata) external;
 function prank(address) external;
 function expectRevert() external;
}
contract EWBOTCSignedHandshakeTest {
 OTCVm constant vm=OTCVm(address(uint160(uint256(keccak256("hevm cheat code")))));
 EWBOTCLendingFacility f;
 RevolvingMockUSDC t;
 address lender;
 address owner;
 bytes32 constant P=keccak256("TEST ONLY EWB collective pledge");
 function setUp() public {
  vm.chainId(1);
  lender=vm.addr(2);
  f=new EWBOTCLendingFacility(vm.addr(1),lender,P,block.timestamp+730 days);
  owner=f.BENEFICIARY();
  RevolvingMockUSDC impl=new RevolvingMockUSDC();
  vm.etch(f.USDC(),address(impl).code);
  t=RevolvingMockUSDC(f.USDC());
  t.mint(lender,1_000_000e6);
  vm.prank(lender);t.approve(address(f),type(uint256).max);
 }
 function sig(uint256 key,uint8 stage,uint256 amount) internal returns(bytes memory){
  (uint8 v,bytes32 r,bytes32 s)=vm.sign(key,f.decisionDigest(stage,amount));
  return abi.encodePacked(r,s,v);
 }
 function handshake() internal {
  f.acceptSecurity(P,sig(1,1,0));
  f.approveCredit(1_000_000e6,sig(2,2,1_000_000e6));
  f.authorizeSettlement(1_000_000e6,sig(2,3,1_000_000e6));
 }
 function testSignedHandshakeDrawRepayRedraw() public {
  handshake();
  require(f.availableCredit()==1_000_000e6,"limit");
  vm.prank(owner);f.drawdown(10_000e6);
  require(t.balanceOf(owner)==10_000e6 && f.availableCredit()==990_000e6,"draw");
  vm.prank(owner);t.approve(address(f),10_000e6);
  vm.prank(owner);f.repay(10_000e6);
  require(f.availableCredit()==1_000_000e6,"restore");
  vm.prank(owner);f.drawdown(10_000e6);
  require(f.outstanding()==10_000e6,"redraw");
 }
 function testRejectWrongUnderwriter() public {
  bytes memory s=sig(2,1,0);
  vm.expectRevert();f.acceptSecurity(P,s);
 }
 function testRejectReplay() public {
  handshake();
  bytes memory s=sig(2,3,1_000_000e6);
  f.authorizeSettlement(1_000_000e6,s);
  vm.expectRevert();f.authorizeSettlement(1_000_000e6,s);
 }
 function testRejectMissingHandshake() public {
  vm.expectRevert();vm.prank(owner);f.drawdown(10_000e6);
 }
 function testRejectRevokedFunding() public {
  handshake();vm.prank(lender);t.approve(address(f),0);
  vm.expectRevert();vm.prank(owner);f.drawdown(10_000e6);
  require(f.outstanding()==0,"debt");
 }
}
