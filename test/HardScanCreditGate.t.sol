// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;


// Specification harness only; not a deployed adapter or evidence of funding.
contract HardScanCreditGateTest {
    function assertEq(uint256 a,uint256 b) internal pure { require(a == b, "assertEq"); }
    function assertLe(uint256 a,uint256 b) internal pure { require(a <= b, "assertLe"); }
    uint256 constant CAP = 1_000_000e6;
    uint256 constant DRAW = 160_000e6;
    function credit(uint256 nav,uint256 retention,uint256 ltv,uint256 principal,uint256 fees,uint256 liquidity,bool gates,bool conflict) internal pure returns(uint256) {
        require(retention <= 10000 && ltv <= 10000 && nav <= type(uint256).max / 10000);
        if (!gates || conflict || principal >= CAP) return 0;
        uint256 secured = nav * retention / 10000 * ltv / 10000;
        if (principal >= secured || fees >= secured-principal) return 0;
        uint256 result = secured-principal-fees;
        uint256 headroom = CAP-principal;
        if (result > headroom) result = headroom;
        return result < liquidity ? result : liquidity;
    }
    function testInitialDrawMath() public pure {
        assertEq(credit(800_000e6,5000,4000,0,0,DRAW,true,false),DRAW);
    }
    function testMissingEvidenceZero() public pure {
        assertEq(credit(5_000_000e6,5000,4000,0,0,CAP,false,false),0);
    }
    function testConflictingLienZero() public pure {
        assertEq(credit(5_000_000e6,5000,4000,0,0,CAP,true,true),0);
    }
    function testNoLiquidityZero() public pure {
        assertEq(credit(5_000_000e6,5000,4000,0,0,0,true,false),0);
    }
    function testNoDoubleDebtSubtraction() public pure {
        assertEq(credit(5_000_000e6,5000,4000,DRAW,0,100_000e6,true,false),100_000e6);
    }
    function testFeesReduceCollateralHeadroom() public pure {
        assertEq(credit(800_000e6,5000,4000,100_000e6,10_000e6,CAP,true,false),50_000e6);
    }
    function testRepaymentRestoresHeadroom() public pure {
        assertEq(credit(5_000_000e6,5000,4000,DRAW,0,CAP,true,false),840_000e6);
        assertEq(credit(5_000_000e6,5000,4000,0,0,CAP,true,false),CAP);
    }
    function testFuzzCreditBounded(uint128 nav,uint64 principal,uint64 fees,uint64 liquidity) public pure {
        uint256 c=credit(nav,5000,4000,principal,fees,liquidity,true,false);
        assertLe(c,liquidity);
        assertLe(c,principal >= CAP ? 0 : CAP-principal);
    }
}
