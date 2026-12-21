// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBTokenBoundAccount.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBWhaleVaultLifecycle.sol";
import "../contracts/EWBCreditBridge.sol";

interface VmDeploy {
    function envOr(string calldata name, address defaultValue) external returns (address);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function envOr(string calldata name, bool defaultValue) external returns (bool);
    function deal(address who, uint256 balance) external;
    function startBroadcast() external;
    function stopBroadcast() external;
}

/// @title DeployFresh
/// @notice The reproducible deployment of the four fresh contracts, in the
///         order of DEPLOYMENT-MANIFEST.md:
///         1. EWBTokenBoundAccount
///         2. EWBFloorOracleFresh(chainlinkEthUsdFeed)
///         3. EWBWhaleVaultLifecycle(oracle, accountImplementation)
///            — the lifecycle vault (deep dive 2), the final authority on
///            collateral release
///         4. EWBCreditBridge (owner = the sender, so run from the admin)
///         and then the owner-only configuration. The ERC-6551 account lien
///         is installed later by the token holder at binding.
///
/// @dev Dry run (simulation only, no key, no transaction):
///      EWB_SIMULATE_FUND=true forge script script/DeployFresh.s.sol:DeployFresh \
///        --rpc-url <RPC_URL> --sender 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf -vv
///      Real run (writes to Mainnet, requires a key or ledger and funds the
///      sender already holds):
///      forge script script/DeployFresh.s.sol:DeployFresh --rpc-url <RPC_URL> \
///        --private-key $KEY --broadcast
///
///      Chain-id is checked (1). The sender is checked against the agreed
///      administrator wallet on every run, simulated or broadcast: the
///      EWB_SIMULATE_FUND flag funds the simulated sender for a dry run and
///      is refused outright in a broadcast run (SimulationFlagDuringBroadcast),
///      so it is never an authorization bypass. The run is NOT atomic: every
///      deployment and every configuration call is its own transaction, so a
///      later revert does not roll back earlier ones — record each hash and
///      address (DEPLOYMENT-MANIFEST.md §7, runbook). Environment:
///      - EWB_ORACLE_FEED        Chainlink ETH/USD feed, default recorded one
///      - EWB_FUNDING_ADDRESS    USDC funding address; if unset, skipped and
///                               the bridge cannot finance until it is set
///      - EWB_LTV_BPS            bridge LTV, default 8100 (81%, owner-set)
///      - EWB_MAX_DEVIATION_BPS  bridge max deviation, default 500 (5%)
///      - EWB_MAX_PER_LOCK_USDC  bridge per-lock cap; REQUIRED, no default
///                               (it is an owner-approved lending parameter)
///      - EWB_TERM_SECONDS       bridge loan term; must equal the agreed
///                               LOCK_TERM_SECONDS (730 days), no other value
///      - EWB_GUARDIAN_ADDRESS   optional separate emergency guardian; if
///                               unset the administrator stays the guardian
///                               (owner decision; setGuardian is owner-only)
///      - EWB_SIMULATE_FUND      true only for a simulation dry run: deals
///                               the sender 1 ETH; refused in a broadcast, in
///                               a resume, and in any context that is not
///                               positively the dry-run context (pinned
///                               Foundry 1.11.0)
///
///      The sender gate and the term validation live in DeployFreshRules so
///      they are testable on their own (test/DeployFreshGate.t.sol).
abstract contract DeployFreshRules {
    VmDeploy internal constant vm =
        VmDeploy(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant CHAIN_ID = 1;
    address public constant ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant CHAINLINK_ETH_USD = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    uint256 public constant EPIC_FLOOR_ETH = 315 ether;
    uint256 public constant SUPER_RARE_FLOOR_ETH = 22 ether;
    /// @notice The agreed loan and collateral term: 730 days, the vault's
    ///         `LOCK_TERM()`. The bridge term must equal it; the bridge caps
    ///         a due date at the lock's expiry, so a draw after binding does
    ///         not outlive the collateral.
    uint256 public constant LOCK_TERM_SECONDS = 730 days;
    /// @notice Foundry 1.11.0 execution contexts (`Vm.ForgeContext` in
    ///         crates/cheatcodes/spec/src/vm.rs): ScriptDryRun = 5,
    ///         ScriptBroadcast = 6, ScriptResume = 7. Read by ABI signature
    ///         (`isContext(uint8)`), because this script is self-contained.
    uint8 public constant FORGE_CONTEXT_SCRIPT_DRY_RUN = 5;
    uint8 public constant FORGE_CONTEXT_SCRIPT_BROADCAST = 6;
    uint8 public constant FORGE_CONTEXT_SCRIPT_RESUME = 7;

    event Deployed(string name, address addr);
    event Configured(string name, uint256 value);
    event Skipped(string name);

    error WrongChain(uint256 chainId);
    error NotAdministrator(address sender);
    error SimulationFlagDuringBroadcast();
    error SimulationNotInDryRun();
    error BroadcastContextUnavailable();
    error LinkMismatch(string field, address actual);
    error TermMismatch(uint256 bridgeTerm, uint256 vaultTerm);
    error MissingConfig(string name);
    error InvalidConfig(string name, uint256 value);

    function _checkCaller() internal {
        bool simulation = vm.envOr("EWB_SIMULATE_FUND", false);
        bool broadcasting = simulation && _isBroadcasting();
        if (simulation && !broadcasting && !_isContext(FORGE_CONTEXT_SCRIPT_DRY_RUN)) {
            // The flag is for a dry run only: any context that is not
            // positively a dry run refuses it, so a shifted Foundry enum
            // fails loudly instead of letting the flag through in a
            // broadcast.
            revert SimulationNotInDryRun();
        }
        _requireCaller(simulation, broadcasting);
    }

    /// @dev The gate itself: the chain must be 1 and the sender must be the
    ///      administrator on every run. `simulation` only funds the sender,
    ///      and only outside a broadcast run. Kept separate so the four
    ///      cases (dry run, broadcast, broadcast + flag, non-admin) are
    ///      testable in test/DeployFreshGate.t.sol.
    function _requireCaller(bool simulation, bool broadcasting) internal {
        if (block.chainid != CHAIN_ID) revert WrongChain(block.chainid);
        if (msg.sender != ADMIN) revert NotAdministrator(msg.sender);
        if (simulation) {
            if (broadcasting) revert SimulationFlagDuringBroadcast();
            vm.deal(ADMIN, 1 ether);
        }
    }

    /// @dev Reads forge-std's `VmSafe.isContext(ForgeContext)` by ABI
    ///      signature (this script is self-contained, no forge-std). If the
    ///      cheatcode cannot be read the run reverts instead of assuming
    ///      "not broadcasting".
    function _isBroadcasting() internal view returns (bool) {
        return _isContext(FORGE_CONTEXT_SCRIPT_BROADCAST)
            || _isContext(FORGE_CONTEXT_SCRIPT_RESUME);
    }

    function _isContext(uint8 context) internal view returns (bool) {
        (bool ok, bytes memory data) = address(vm).staticcall(
            abi.encodeWithSignature("isContext(uint8)", context)
        );
        if (!ok || data.length < 32) revert BroadcastContextUnavailable();
        return abi.decode(data, (bool));
    }

    // The per-lock cap is a lending parameter the owner approves: it has
    // no default and must be supplied explicitly. The term is the agreed
    // 730 days, not any non-zero value. Every term is validated before any
    // transaction is started.
    function _validateTerms() internal {
        _validateTermsWith(
            vm.envOr("EWB_MAX_PER_LOCK_USDC", uint256(0)),
            vm.envOr("EWB_LTV_BPS", uint256(8100)),
            vm.envOr("EWB_MAX_DEVIATION_BPS", uint256(500)),
            vm.envOr("EWB_TERM_SECONDS", LOCK_TERM_SECONDS)
        );
    }

    /// @dev The term rules on their own, so they are testable without the
    ///      environment (test/DeployFreshGate.t.sol).
    function _validateTermsWith(
        uint256 maxPerLockUsdc,
        uint256 ltvBps,
        uint256 maxDeviationBps,
        uint256 termSeconds
    ) internal pure {
        if (maxPerLockUsdc == 0) revert MissingConfig("EWB_MAX_PER_LOCK_USDC");
        if (ltvBps == 0 || ltvBps > 10000) revert InvalidConfig("EWB_LTV_BPS", ltvBps);
        if (maxDeviationBps == 0 || maxDeviationBps > 10000) {
            revert InvalidConfig("EWB_MAX_DEVIATION_BPS", maxDeviationBps);
        }
        if (termSeconds != LOCK_TERM_SECONDS) {
            revert InvalidConfig("EWB_TERM_SECONDS", termSeconds);
        }
    }
}

/// @title DeployFresh
/// @notice The four fresh deployments and their owner-only configuration, in
///         the order of DEPLOYMENT-MANIFEST.md.
contract DeployFresh is DeployFreshRules {
    function run()
        external
        returns (address accountImplementation, address oracle, address vault, address bridge)
    {
        _checkCaller();
        _validateTerms();
        address feed = vm.envOr("EWB_ORACLE_FEED", CHAINLINK_ETH_USD);

        vm.startBroadcast();

        accountImplementation = _deployAccount();
        oracle = _deployOracle(feed);
        vault = _deployVault(oracle, accountImplementation);
        _applyGuardian(vault);
        bridge = _deployBridge(vault, oracle);
        _applyFunding(bridge);
        _applyTerms(bridge);
        _linkVault(vault, bridge);

        vm.stopBroadcast();
    }

    function _deployAccount() private returns (address accountImplementation) {
        accountImplementation = address(new EWBTokenBoundAccount());
        emit Deployed("EWBTokenBoundAccount", accountImplementation);
    }

    function _deployOracle(address feed) private returns (address oracle) {
        EWBFloorOracleFresh floorOracle = new EWBFloorOracleFresh(feed);
        oracle = address(floorOracle);
        emit Deployed("EWBFloorOracleFresh", oracle);
        floorOracle.setTierFloor(0, EPIC_FLOOR_ETH);
        emit Configured("tierFloor[0]", EPIC_FLOOR_ETH);
        floorOracle.setTierFloor(1, SUPER_RARE_FLOOR_ETH);
        emit Configured("tierFloor[1]", SUPER_RARE_FLOOR_ETH);
        // Read the two floors back, as read from the contract.
        if (floorOracle.getTierFloorETH(0) != EPIC_FLOOR_ETH) {
            revert InvalidConfig("tierFloor[0]", floorOracle.getTierFloorETH(0));
        }
        if (floorOracle.getTierFloorETH(1) != SUPER_RARE_FLOOR_ETH) {
            revert InvalidConfig("tierFloor[1]", floorOracle.getTierFloorETH(1));
        }
    }

    function _deployVault(address oracle, address accountImplementation)
        private
        returns (address vault)
    {
        vault = address(new EWBWhaleVaultLifecycle(oracle, accountImplementation));
        emit Deployed("EWBWhaleVaultLifecycle", vault);
    }

    function _applyGuardian(address vault) private {
        address guardian = vm.envOr("EWB_GUARDIAN_ADDRESS", address(0));
        if (guardian != address(0) && guardian != ADMIN) {
            EWBWhaleVaultLifecycle(vault).setGuardian(guardian);
            emit Configured("guardian", uint256(uint160(guardian)));
        } else {
            emit Configured("guardian", uint256(uint160(ADMIN)));
        }
    }

    function _deployBridge(address vault, address oracle) private returns (address bridge) {
        EWBCreditBridge creditBridge = new EWBCreditBridge();
        bridge = address(creditBridge);
        emit Deployed("EWBCreditBridge", bridge);
        creditBridge.setVault(vault);
        creditBridge.setOracle(oracle);
        creditBridge.setUsdc(USDC);
    }

    function _applyFunding(address bridge) private {
        address funding = vm.envOr("EWB_FUNDING_ADDRESS", address(0));
        if (funding != address(0)) {
            EWBCreditBridge(bridge).setFundingAddress(funding);
            emit Configured("fundingAddress", uint256(uint160(funding)));
        } else {
            emit Skipped("fundingAddress: setFundingAddress before finance");
        }
    }

    function _applyTerms(address bridge) private {
        EWBCreditBridge creditBridge = EWBCreditBridge(bridge);
        uint256 value = vm.envOr("EWB_LTV_BPS", uint256(8100));
        creditBridge.setLtvBps(value);
        emit Configured("ltvBps", value);
        value = vm.envOr("EWB_MAX_DEVIATION_BPS", uint256(500));
        creditBridge.setMaxDeviationBps(value);
        emit Configured("maxDeviationBps", value);
        value = vm.envOr("EWB_MAX_PER_LOCK_USDC", uint256(0));
        creditBridge.setMaxPerLockUsdc(value);
        emit Configured("maxPerLockUsdc", value);
        value = vm.envOr("EWB_TERM_SECONDS", LOCK_TERM_SECONDS);
        creditBridge.setTermSeconds(value);
        emit Configured("termSeconds", value);
    }

    function _linkVault(address vault, address bridge) private {
        EWBWhaleVaultLifecycle(vault).setCreditBridge(bridge);
        emit Configured("vault.creditBridge", uint256(uint160(bridge)));
        _verifyLinks(vault, bridge);
    }

    /// @dev Reads back the paired-contract links as configured: `setVault`
    ///      on the bridge is the back-reference that `setCreditBridge`
    ///      checked, the bridge's `whaleVault()` points at this vault, the
    ///      vault records this bridge, and the bridge loan term equals the
    ///      vault's 730-day `LOCK_TERM()`.
    function _verifyLinks(address vault, address bridge) private view {
        if (EWBCreditBridge(bridge).vault() != vault) {
            revert LinkMismatch("bridge.vault", EWBCreditBridge(bridge).vault());
        }
        if (EWBCreditBridge(bridge).whaleVault() != vault) {
            revert LinkMismatch("bridge.whaleVault", EWBCreditBridge(bridge).whaleVault());
        }
        if (EWBWhaleVaultLifecycle(vault).creditBridge() != bridge) {
            revert LinkMismatch(
                "vault.creditBridge", EWBWhaleVaultLifecycle(vault).creditBridge()
            );
        }
        uint256 bridgeTerm = EWBCreditBridge(bridge).termSeconds();
        uint256 vaultTerm = EWBWhaleVaultLifecycle(vault).LOCK_TERM();
        if (bridgeTerm != vaultTerm) revert TermMismatch(bridgeTerm, vaultTerm);
    }
}
