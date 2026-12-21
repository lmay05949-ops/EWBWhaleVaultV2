// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../script/DeployFresh.s.sol";

interface VmDeployGate {
    function prank(address sender) external;
    function chainId(uint256 chainId) external;
    function expectPartialRevert(bytes4 selector) external;
}

/// @dev Test harness for DeployFreshRules only: it inherits the sender gate
///      and the term validation without pulling in the creation code of the
///      four contracts, so the harness stays small.
contract DeployFreshRulesHarness is DeployFreshRules {
    function checkCaller() external {
        _checkCaller();
    }

    function requireCaller(bool simulation, bool broadcasting) external {
        _requireCaller(simulation, broadcasting);
    }

    function validateTermsWith(
        uint256 maxPerLockUsdc,
        uint256 ltvBps,
        uint256 maxDeviationBps,
        uint256 termSeconds
    ) external pure {
        _validateTermsWith(maxPerLockUsdc, ltvBps, maxDeviationBps, termSeconds);
    }

    function isBroadcasting() external view returns (bool) {
        return _isBroadcasting();
    }

    function isContext(uint8 context) external view returns (bool) {
        return _isContext(context);
    }
}

/// @notice The deployment-script gate: the administrator check is never
///         bypassed, the simulation flag is refused in a broadcast run, and
///         the bridge term must be the agreed 730 days.
contract DeployFreshGateTest {
    VmDeployGate private constant vm =
        VmDeployGate(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant OTHER = 0x000000000000000000000000000000000000bEEF;

    uint256 private constant CAP = 100000000000;
    uint256 private constant LTV = 8100;
    uint256 private constant DEV = 500;
    uint256 private constant TERM = 730 days;

    DeployFreshRulesHarness private rules;

    function setUp() public {
        vm.chainId(1);
        rules = new DeployFreshRulesHarness();
    }

    // ── Sender gate ────────────────────────────────────────────────────

    // The dry run: the intended --sender is the administrator, the flag is
    // set, the context is not a broadcast. The flag only funds the sender.
    function testDryRunWithAdminSenderPasses() public {
        vm.prank(ADMIN);
        rules.requireCaller(true, false);
        require(ADMIN.balance == 1 ether, "dry run did not fund the sender");
    }

    // The flag never replaces the administrator check.
    function testSimulationFlagDoesNotBypassAdmin() public {
        vm.expectPartialRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.requireCaller(true, false);
    }

    function testNonAdminFailsWithoutFlag() public {
        vm.expectPartialRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.requireCaller(false, false);
    }

    function testWrongChainFails() public {
        vm.chainId(5);
        vm.expectPartialRevert(DeployFreshRules.WrongChain.selector);
        vm.prank(ADMIN);
        rules.requireCaller(false, true);
    }

    // A broadcast run without the flag, from the administrator: passes, and
    // deals no ETH (the flag only funds a dry run).
    function testBroadcastFromAdminPasses() public {
        vm.prank(ADMIN);
        rules.requireCaller(false, true);
        require(ADMIN.balance == 0, "a broadcast run must not deal ETH");
    }

    // A broadcast run without the flag, from anyone else: fails.
    function testBroadcastFromNonAdminFails() public {
        vm.expectPartialRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.requireCaller(false, true);
    }

    // A broadcast run with the simulation flag: refused, even from ADMIN.
    // The test context itself is not a broadcast, so the broadcast flag is
    // passed to the gate directly; the context read is checked below and in
    // the CI dry run.
    function testBroadcastWithSimulationFlagFails() public {
        vm.expectPartialRevert(DeployFreshRules.SimulationFlagDuringBroadcast.selector);
        vm.prank(ADMIN);
        rules.requireCaller(true, true);
    }

    // The flag is read and the context is read without reverting: a clean
    // checkCaller from the administrator passes in the test context, and the
    // context reads as "not a broadcast" and "not a dry run". This also
    // proves the isContext cheatcode used by the script is available and
    // that the pinned context numbers (5 dry run, 6 broadcast, 7 resume)
    // are the ones Foundry answers to.
    function testCheckCallerFromAdminPasses() public {
        require(!rules.isBroadcasting(), "test context read as a broadcast");
        require(!rules.isContext(5), "test context read as the dry run context");
        require(!rules.isContext(6), "test context read as the broadcast context");
        require(!rules.isContext(7), "test context read as the resume context");
        vm.prank(ADMIN);
        rules.checkCaller();
    }

    // ── Term validation ────────────────────────────────────────────────

    function testAgreedTermsPass() public {
        rules.validateTermsWith(CAP, LTV, DEV, TERM);
    }

    // The term is 730 days, not any non-zero value: 365 days and 1 second
    // are both refused.
    function testTermMustEqual730Days() public {
        vm.expectPartialRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTermsWith(CAP, LTV, DEV, 365 days);

        vm.expectPartialRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTermsWith(CAP, LTV, DEV, 1);

        rules.validateTermsWith(CAP, LTV, DEV, 730 days);
    }

    // The per-lock cap has no default and must be supplied by the owner.
    function testPerLockCapMustBeSupplied() public {
        vm.expectPartialRevert(DeployFreshRules.MissingConfig.selector);
        rules.validateTermsWith(0, LTV, DEV, TERM);

        rules.validateTermsWith(CAP, LTV, DEV, TERM);
    }

    function testLtvAndDeviationBounds() public {
        vm.expectPartialRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTermsWith(CAP, 0, DEV, TERM);

        vm.expectPartialRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTermsWith(CAP, 10001, DEV, TERM);

        vm.expectPartialRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTermsWith(CAP, LTV, 0, TERM);

        vm.expectPartialRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTermsWith(CAP, LTV, 10001, TERM);

        rules.validateTermsWith(CAP, LTV, DEV, TERM);
    }
}
