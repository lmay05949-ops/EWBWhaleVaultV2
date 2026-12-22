// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "../contracts/BalletUsdcReview.sol";

interface VmReview {
    function chainId(uint256) external;
    function etch(address, bytes calldata) external;
    function prank(address) external;
}

contract BalletUsdcReviewLocal {
    VmReview constant vm = VmReview(address(uint160(uint256(keccak256("hevm cheat code")))));
    UsdcEscrowLeg escrow;
    BalletUsdcReview reader;
    uint256 public totalSupply;

    function backingAddress() external view returns (address) {
        return address(escrow);
    }

    function balanceOf(address) external pure returns (uint256) {
        return 100e6;
    }

    function setUp() public {
        vm.chainId(1);
        escrow = new UsdcEscrowLeg();
        reader = new BalletUsdcReview();
        vm.etch(escrow.USDC(), address(this).code);
    }

    function testUnlinkedCannotBeCounted() public {
        (bool ok,) = address(reader).staticcall(abi.encodeCall(reader.review, (escrow)));
        require(!ok);
    }

    function testReserveMath() public {
        vm.prank(escrow.OWNER());
        escrow.setBackingToken(address(this));
        totalSupply = 90 ether + 1;
        (,, uint256 reserve, uint256 extra, uint256 gap) = reader.review(escrow);
        require(reserve == 90000001 && extra == 9999999 && gap == 0);
        totalSupply = 100 ether;
        (,,, extra, gap) = reader.review(escrow);
        require(extra == 0 && gap == 0);
        totalSupply++;
        (,,, extra, gap) = reader.review(escrow);
        require(extra == 0 && gap == 1);
    }
}
