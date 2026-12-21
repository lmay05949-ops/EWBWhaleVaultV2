// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../script/DeployFresh.s.sol";

interface VmDeployGate {
    function prank(address sender) external;
    function chainId(uint256 chainId) external;
    function setEnv(string calldata name, string calldata value) external;
    function expectRevert(bytes4 selector) external;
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

    function validateTerms() external {
        _validateTerms();
    }

    function isBroadcasting() external view returns (bool) {
        return _isBroadcasting();
    }
}

/// @notice The deployment-script gate: the administrator check is never
///         bypassed, the simulation flag is refused in a broadcast run, and
///         the bridge term must be the agreed 365 days.
contract DeployFreshGateTest {
    VmDeployGate private constant vm =
        VmDeployGate(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant OTHER = 0x000000000000000000000000000000000000bEEF;

    DeployFreshRulesHarness private rules;

    function setUp() public {
        vm.chainId(1);
        rules = new DeployFreshRulesHarness();
        vm.setEnv("EWB_MAX_PER_LOCK_USDC", "100000000000");
        vm.setEnv("EWB_LTV_BPS", "8100");
        vm.setEnv("EWB_MAX_DEVIATION_BPS", "500");
        vm.setEnv("EWB_TERM_SECONDS", "31536000");
        vm.setEnv("EWB_SIMULATE_FUND", "false");
    }

    // The dry run: the intended --sender is the administrator, the flag is
    // set, and the context is not a broadcast. The flag only funds the
    // sender. This also reads isContext, so an unavailable cheatcode fails
    // here rather than passing silently.
    function testDryRunWithAdminSenderPasses() public {
        vm.setEnv("EWB_SIMULATE_FUND", "true");
        require(!rules.isBroadcasting(), "test context read as a broadcast");
        vm.prank(ADMIN);
        rules.checkCaller();
        require(ADMIN.balance == 1 ether, "dry run did not fund the sender");
    }

    // The flag never replaces the administrator check.
    function testSimulationFlagDoesNotBypassAdmin() public {
        vm.setEnv("EWB_SIMULATE_FUND", "true");
        vm.expectRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.checkCaller();
    }

    function testNonAdminFailsWithoutFlag() public {
        vm.expectRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.checkCaller();
    }

    function testWrongChainFails() public {
        vm.chainId(5);
        vm.expectRevert(DeployFreshRules.WrongChain.selector);
        vm.prank(ADMIN);
        rules.checkCaller();
    }

    // A broadcast run without the flag, from the administrator: passes.
    function testBroadcastFromAdminPasses() public {
        vm.prank(ADMIN);
        rules.requireCaller(false, true);
        require(ADMIN.balance == 0, "a broadcast run must not deal ETH");
    }

    // A broadcast run without the flag, from anyone else: fails.
    function testBroadcastFromNonAdminFails() public {
        vm.expectRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.requireCaller(false, true);
    }

    // A broadcast run with the simulation flag: refused, even from ADMIN.
    // The test context itself is not a broadcast, so the broadcast flag is
    // passed to the gate directly (the isContext read is checked separately
    // in testDryRunWithAdminSenderPasses and in the CI dry run).
    function testBroadcastWithSimulationFlagFails() public {
        vm.setEnv("EWB_SIMULATE_FUND", "true");
        vm.expectRevert(DeployFreshRules.SimulationFlagDuringBroadcast.selector);
        vm.prank(ADMIN);
        rules.requireCaller(true, true);
    }

    // A dry run with a non-admin sender and no flag: still the admin only.
    function testDryRunWithoutFlagNeedsAdmin() public {
        vm.expectRevert(DeployFreshRules.NotAdministrator.selector);
        vm.prank(OTHER);
        rules.checkCaller();
    }

    // The agreed terms pass unchanged.
    function testAgreedTermsPass() public {
        rules.validateTerms();
    }

    // The term is 365 days, not any non-zero value: 730 days and 1 second
    // are both refused.
    function testTermMustEqual365Days() public {
        vm.setEnv("EWB_TERM_SECONDS", "63072000");
        vm.expectRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_TERM_SECONDS", "1");
        vm.expectRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_TERM_SECONDS", "31536000");
        rules.validateTerms();
    }

    // The per-lock cap has no default and must be supplied by the owner.
    function testPerLockCapMustBeSupplied() public {
        vm.setEnv("EWB_MAX_PER_LOCK_USDC", "0");
        vm.expectRevert(DeployFreshRules.MissingConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_MAX_PER_LOCK_USDC", "100000000000");
        rules.validateTerms();
    }

    function testLtvAndDeviationBounds() public {
        vm.setEnv("EWB_LTV_BPS", "0");
        vm.expectRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_LTV_BPS", "10001");
        vm.expectRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_LTV_BPS", "8100");
        vm.setEnv("EWB_MAX_DEVIATION_BPS", "0");
        vm.expectRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_MAX_DEVIATION_BPS", "10001");
        vm.expectRevert(DeployFreshRules.InvalidConfig.selector);
        rules.validateTerms();

        vm.setEnv("EWB_MAX_DEVIATION_BPS", "500");
        rules.validateTerms();
    }
}
