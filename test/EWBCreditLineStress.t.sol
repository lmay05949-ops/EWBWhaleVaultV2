// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

// Stress scenarios for the lock → lend → credit-line path, run against the
// EWBCreditBridge's existing mocks (imported from the unit suite). These are
// unit-level stress probes: they move no real USDC and deploy nothing.
import "./EWBCreditBridge.t.sol";
import {DeedGateMock} from "./DeedGateMock.sol";

interface VmStress {
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function expectRevert() external;
    function expectPartialRevert(bytes4 selector) external;
}

contract EWBCreditLineStressTest {
    VmStress private constant vm = VmStress(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    uint256 private constant ONE_USDC = 1e6;
    uint256 private constant FACE_ETH = 315 ether;
    uint256 private constant FACE_USD = 630_000e8;
    uint256 private constant FLOOR = 315 ether;
    uint256 private constant ETH_USD = 2_000e18;
    uint256 private constant MAX_PRINCIPAL = 189_000 * ONE_USDC;
    uint256 private constant FACILITY = 1_000_000 * ONE_USDC;

    address private constant BORROWER = address(0xB0B);
    address private constant FUNDING = address(0xF00D);

    uint256 private now;

    EWBCreditBridge private bridge;
    MockUSDCBridge private usdc;
    MockVaultBridge private vault;
    MockOracleBridge private oracle;

    function setUp() public {
        now = 1_800_000_000;
        vm.warp(now);

        usdc = new MockUSDCBridge();
        vault = new MockVaultBridge();
        oracle = new MockOracleBridge();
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
    }

    function _lock(uint256 lockId, uint256 tokenId) private {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        vault.setLock(lockId, ids, FACE_ETH, FACE_USD, now - 1, now + 30 days, true, "stress");
    }

    /// Five 315 ETH locks each draw the 189,000 USDC per-lock cap from the
    /// 1,000,000 USDC facility; total exposure must equal the sum and every
    /// lock must still be locked against withdrawal while its debt stands.
    function testStress_FacilityDrainsAcrossFiveLocks() public {
        uint256 total = 0;
        for (uint256 i = 10; i < 15; i++) {
            _lock(i, 700 + i);
            uint256 loanId = bridge.finance(i, BORROWER, MAX_PRINCIPAL);
            require(loanId >= 1, "loan not created");
            require(bridge.outstandingDebt(i) == MAX_PRINCIPAL, "debt mismatch");
            require(!bridge.canUnlock(i), "unlock allowed while debt stands");
            total += MAX_PRINCIPAL;
        }
        require(total == 945_000 * ONE_USDC, "exposure arithmetic");
        require(bridge.totalOutstandingUsdc() == total, "aggregate outstanding mismatch");
        require(usdc.balanceOf(FUNDING) == FACILITY - total, "facility not drawn down");
    }

    /// Five successive partial repayments of a tenth of the principal must each
    /// reduce the outstanding debt and none may release the lock early.
    function testStress_PartialRepaymentsReduceDebt() public {
        _lock(1, 701);
        uint256 loanId = bridge.finance(1, BORROWER, MAX_PRINCIPAL);

        uint256 step = MAX_PRINCIPAL / 10;
        usdc.mint(BORROWER, MAX_PRINCIPAL);
        vm.prank(BORROWER);
        usdc.approve(address(bridge), type(uint256).max);

        uint256 previous = bridge.outstandingDebt(1);
        for (uint256 i = 0; i < 5; i++) {
            vm.prank(BORROWER);
            bridge.repay(loanId, step);
            uint256 remaining = bridge.outstandingDebt(1);
            require(remaining < previous, "debt did not fall");
            require(!bridge.canUnlock(1), "unlock allowed during repayment");
            previous = remaining;
        }
        require(previous <= MAX_PRINCIPAL - 5 * step, "repayments not applied");
    }

    /// Default after expiry blocks unlocking; write-off then releases the lock.
    function testStress_DefaultBlocksUnlockUntilWriteOff() public {
        _lock(20, 720);
        uint256 loanId = bridge.finance(20, BORROWER, MAX_PRINCIPAL);
        require(!bridge.canUnlock(20), "unlock allowed with debt");

        vm.warp(now + 400 days);
        bridge.markDefault(loanId);
        require(!bridge.canUnlock(20), "unlock allowed after default");

        bridge.writeOff(loanId);
        require(bridge.canUnlock(20), "lock not released after write-off");
    }

    /// The same lock cannot be financed twice while its first loan stands.
    function testStress_DoubleFinancingIsRefused() public {
        _lock(30, 730);
        bridge.finance(30, BORROWER, MAX_PRINCIPAL);
        vm.expectPartialRevert(EWBCreditBridge.LockAlreadyFinanced.selector);
        bridge.finance(30, BORROWER, 1_000 * ONE_USDC);
    }
}
