// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

// Three full lending loops and stress scenarios for EWBCreditBridge, run against
// the mocks in EWBRoundLoop.t.sol. Loop 1 runs three consecutive rounds on one
// lock; loop 2 runs three locks for three rounds interleaved; loop 3 runs
// default, recovery and write-off across three locks. Unit-level only: no
// network, no real USDC, no deployment, no signing. Financial HOLD stays in force.
import "./EWBRoundLoop.t.sol";

contract EWBThreeLendingLoopsStressTest {
    VmRoundLoop private constant vm = VmRoundLoop(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    uint256 private constant ONE_USDC = 1e6;
    uint256 private constant FACE_ETH = 315 ether;
    uint256 private constant FACE_USD = 630_000e8;
    uint256 private constant FLOOR = 315 ether;
    uint256 private constant ETH_USD = 2_000e18;
    uint256 private constant MAX_PRINCIPAL = 189_000 * ONE_USDC;
    uint256 private constant FACILITY = 3_000_000 * ONE_USDC;

    address private constant BORROWER = address(0xB0B);
    address private constant FUNDING = address(0xF00D);

    uint256 private now;

    EWBCreditBridge private bridge;
    RoundMockUsdc private usdc;
    RoundMockVault private vault;
    RoundMockOracle private oracle;

    function setUp() public {
        now = 1_800_000_000;
        vm.warp(now);

        usdc = new RoundMockUsdc();
        vault = new RoundMockVault();
        oracle = new RoundMockOracle();
        bridge = new EWBCreditBridge();

        vault.setOracle(address(oracle));
        vault.setCreditBridge(address(bridge));
        oracle.set(FLOOR, ETH_USD, false, 0, 0);

        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(address(usdc));
        bridge.setFundingAddress(FUNDING);
        bridge.setMaxPerLockUsdc(MAX_PRINCIPAL);

        DeedGateMock deed = new DeedGateMock();
        deed.setVault(address(vault));
        bridge.setDeedAuthority(address(deed));

        usdc.mint(FUNDING, FACILITY);
        vm.prank(FUNDING);
        usdc.approve(address(bridge), type(uint256).max);

        _setLock(1, 761);
        _setLock(2, 871);
        _setLock(3, 636);

        usdc.mint(BORROWER, 3_000_000 * ONE_USDC);
        vm.prank(BORROWER);
        usdc.approve(address(bridge), type(uint256).max);
    }

    function _setLock(uint256 lockId, uint256 tokenId) private {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        vault.setLock(
            lockId, ids, FACE_ETH, FACE_USD, block.timestamp - 1, block.timestamp + 30 days, true, "three loops"
        );
    }

    /// @dev Invariants that must hold after every finance, repayment, recovery
    ///      and write-off: per-lock debt sums to the aggregate, the funding
    ///      address holds the undrawn facility, and principal equals settled
    ///      plus outstanding USDC.
    function _checkLive() private view {
        uint256 perLock = bridge.outstandingByLock(1) + bridge.outstandingByLock(2) + bridge.outstandingByLock(3);
        require(perLock == bridge.totalOutstandingUsdc(), "per-lock debt != total outstanding");
        uint256 expectedFacility = FACILITY - bridge.totalOutstandingUsdc() - bridge.totalWrittenOffUsdc();
        require(usdc.balanceOf(FUNDING) == expectedFacility, "facility accounting broken");
        require(
            bridge.totalPrincipalUsdc()
                == bridge.totalRepaidUsdc() + bridge.totalRecoveredUsdc() + bridge.totalWrittenOffUsdc()
                    + bridge.totalOutstandingUsdc(),
            "principal != repaid + recovered + written off + outstanding"
        );
    }

    /// Loop 1: three consecutive full rounds on the same lock, each with a
    /// partial repayment first, a refused early reconcile, full repayment,
    /// reconciliation and a fresh round only after the checks pass.
    function testStress_LoopOneThreeRoundsOnOneLock() public {
        uint256[3] memory principals = [uint256(189_000 * ONE_USDC), 120_000 * ONE_USDC, 45_000 * ONE_USDC];
        uint256 repaid;

        for (uint256 r = 0; r < 3; r++) {
            require(bridge.nextRoundAllowed(1), "round should be allowed");
            uint256 loanId = bridge.finance(1, BORROWER, principals[r]);
            require(loanId == r + 1, "loan id");
            require(bridge.roundsByLock(1) == r + 1, "rounds by lock");
            require(bridge.outstandingByLock(1) == principals[r], "debt after finance");
            require(!bridge.nextRoundAllowed(1), "next round must wait for repayment");
            require(!bridge.canUnlock(1), "unlock must wait for repayment");

            vm.prank(BORROWER);
            bridge.repay(loanId, principals[r] / 2);
            require(!bridge.canUnlock(1), "unlock must wait for full repayment");
            require(bridge.roundState(r + 1) == 1, "round still open");
            vm.expectPartialRevert(EWBCreditBridge.RoundNotClosed.selector);
            bridge.reconcileRound(r + 1);

            vm.prank(BORROWER);
            bridge.repay(loanId, principals[r] - principals[r] / 2);
            repaid += principals[r];
            require(bridge.outstandingByLock(1) == 0, "debt not zero");
            bridge.reconcileRound(r + 1);
            require(bridge.roundState(r + 1) == 2, "round not reconciled");
            require(bridge.nextRoundAllowed(1), "next round should be allowed");
            require(bridge.canUnlock(1), "unlock should be allowed");
            _checkLive();
        }

        require(bridge.loanCount() == 3, "three loans");
        require(bridge.roundCount() == 3, "three rounds");
        require(bridge.totalRepaidUsdc() == repaid, "total repaid");
        require(bridge.totalOutstandingUsdc() == 0, "outstanding must be zero");
        require(usdc.balanceOf(FUNDING) == FACILITY, "facility must be whole again");
    }

    /// Loop 2: three locks run three rounds each, interleaved. Every finance
    /// and every repayment is checked against the aggregate accounting before
    /// the next step, so no lock can borrow against another lock's room.
    function testStress_LoopTwoThreeLocksThreeRoundsInterleaved() public {
        uint256[3] memory base = [uint256(189_000 * ONE_USDC), 150_000 * ONE_USDC, 90_000 * ONE_USDC];
        uint256 repaid;

        for (uint256 r = 0; r < 3; r++) {
            uint256[3] memory loans;
            uint256[3] memory principals;
            for (uint256 l = 1; l <= 3; l++) {
                principals[l - 1] = base[l - 1] - r * (10_000 * ONE_USDC);
                require(bridge.nextRoundAllowed(l), "lock not ready for next round");
                loans[l - 1] = bridge.finance(l, BORROWER, principals[l - 1]);
                require(bridge.outstandingByLock(l) == principals[l - 1], "debt mismatch after finance");
                _checkLive();
            }
            for (uint256 l = 1; l <= 3; l++) {
                vm.prank(BORROWER);
                bridge.repay(loans[l - 1], 10_000 * ONE_USDC);
                require(!bridge.canUnlock(l), "unlock blocked during partial repayment");
                _checkLive();
            }
            for (uint256 l = 1; l <= 3; l++) {
                vm.prank(BORROWER);
                bridge.repay(loans[l - 1], principals[l - 1] - 10_000 * ONE_USDC);
                repaid += principals[l - 1];
                require(bridge.outstandingByLock(l) == 0, "lock debt not cleared");
                _checkLive();
            }
            for (uint256 l = 3; l >= 1; l--) {
                uint256 roundId = r * 3 + l;
                bridge.reconcileRound(roundId);
                require(bridge.roundState(roundId) == 2, "round not reconciled");
            }
            for (uint256 l = 1; l <= 3; l++) {
                require(bridge.nextRoundAllowed(l), "next round blocked after reconcile");
                require(bridge.canUnlock(l), "lock still locked after reconcile");
            }
        }

        require(bridge.loanCount() == 9, "nine loans");
        require(bridge.roundCount() == 9, "nine rounds");
        for (uint256 l = 1; l <= 3; l++) {
            require(bridge.roundsByLock(l) == 3, "three rounds per lock");
        }
        require(bridge.totalRepaidUsdc() == repaid, "total repaid");
        require(bridge.totalOutstandingUsdc() == 0, "outstanding must be zero");
        require(usdc.balanceOf(FUNDING) == FACILITY, "facility must be whole again");
    }

    /// Loop 3: three locks default after the term; one is partly recovered and
    /// written off, one fully recovered, one fully written off. Every lock is
    /// released only after its debt is resolved and reconciled, and each lock
    /// can open a fresh round afterwards.
    function testStress_LoopThreeDefaultRecoveryWriteOff() public {
        uint256 loan1 = bridge.finance(1, BORROWER, 189_000 * ONE_USDC);
        uint256 loan2 = bridge.finance(2, BORROWER, 100_000 * ONE_USDC);
        uint256 loan3 = bridge.finance(3, BORROWER, 50_000 * ONE_USDC);
        _checkLive();

        vm.expectPartialRevert(EWBCreditBridge.NotDueYet.selector);
        bridge.markDefault(loan1);

        vm.warp(block.timestamp + 365 days + 1);
        bridge.markDefault(loan1);
        bridge.markDefault(loan2);
        bridge.markDefault(loan3);
        require(!bridge.canUnlock(1) && !bridge.canUnlock(2) && !bridge.canUnlock(3), "default must block unlock");

        vm.prank(BORROWER);
        bridge.repay(loan1, 39_000 * ONE_USDC);
        bridge.writeOff(loan1);
        require(bridge.outstandingByLock(1) == 0, "lock 1 not cleared by write-off");

        vm.prank(BORROWER);
        bridge.repay(loan2, 100_000 * ONE_USDC);

        bridge.writeOff(loan3);
        require(bridge.outstandingByLock(3) == 0, "lock 3 not cleared by write-off");

        require(bridge.totalRecoveredUsdc() == 139_000 * ONE_USDC, "recovered total");
        require(bridge.totalWrittenOffUsdc() == 200_000 * ONE_USDC, "written-off total");
        require(bridge.totalOutstandingUsdc() == 0, "outstanding must be zero");
        require(usdc.balanceOf(FUNDING) == FACILITY - 200_000 * ONE_USDC, "written-off USDC stays out");
        _checkLive();

        require(bridge.canUnlock(1) && bridge.canUnlock(2) && bridge.canUnlock(3), "unlock after resolution");
        bridge.reconcileRound(3);
        bridge.reconcileRound(2);
        bridge.reconcileRound(1);
        require(bridge.roundState(1) == 2 && bridge.roundState(2) == 2 && bridge.roundState(3) == 2, "reconcile");

        // The warp past the due date also passed the lock expiry; restore live
        // locks and confirm each can open another round after resolution.
        _setLock(1, 761);
        _setLock(2, 871);
        _setLock(3, 636);
        require(
            bridge.nextRoundAllowed(1) && bridge.nextRoundAllowed(2) && bridge.nextRoundAllowed(3),
            "next round blocked after resolution"
        );
        uint256 nextLoan = bridge.finance(1, BORROWER, 10_000 * ONE_USDC);
        require(nextLoan == 4, "second-cycle loan id");
        require(bridge.roundsByLock(1) == 2, "second cycle round");
        _checkLive();
    }

    /// Guards stay closed under repeated attempts: per-lock cap, LTV limit,
    /// double financing and reconcile after a part repayment.
    function testStress_LoopGuardsHoldUnderPressure() public {
        bridge.setMaxPerLockUsdc(100_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.AbovePerLockCap.selector);
        bridge.finance(1, BORROWER, 150_000 * ONE_USDC);
        bridge.setMaxPerLockUsdc(MAX_PRINCIPAL);

        vm.expectPartialRevert(EWBCreditBridge.AboveLtv.selector);
        bridge.finance(1, BORROWER, 190_000 * ONE_USDC);

        uint256 loanId = bridge.finance(1, BORROWER, 50_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.LockAlreadyFinanced.selector);
        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);

        vm.prank(BORROWER);
        bridge.repay(loanId, 20_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.RoundNotClosed.selector);
        bridge.reconcileRound(1);
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeUnlock(1);
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeWithdraw(1);
        _checkLive();
    }
}
