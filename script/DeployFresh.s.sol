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
///      Chain-id is checked (1). The sender must be the agreed administrator
///      wallet in a real run (the vault and oracle owners are that constant,
///      and the bridge's owner is its deployer). Environment:
///      - EWB_ORACLE_FEED        Chainlink ETH/USD feed, default recorded one
///      - EWB_FUNDING_ADDRESS    USDC funding address; if unset, skipped and
///                               the bridge cannot finance until it is set
///      - EWB_LTV_BPS            bridge LTV, default 8100 (81%, owner-set)
///      - EWB_MAX_DEVIATION_BPS  bridge max deviation, default 500 (5%)
///      - EWB_MAX_PER_LOCK_USDC  bridge per-lock cap; REQUIRED, no default
///                               (it is an owner-approved lending parameter)
///      - EWB_TERM_SECONDS       bridge loan term, default 365 days
///      - EWB_GUARDIAN_ADDRESS   optional separate emergency guardian; if
///                               unset the administrator stays the guardian
///                               (owner decision; setGuardian is owner-only)
///      - EWB_SIMULATE_FUND      true only for a simulation dry run: deals
///                               the sender 1 ETH so the dry run can simulate;
///                               it never masks an unfunded real broadcast.
contract DeployFresh {
    VmDeploy private constant vm =
        VmDeploy(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant CHAIN_ID = 1;
    address public constant ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant CHAINLINK_ETH_USD = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    uint256 public constant EPIC_FLOOR_ETH = 315 ether;
    uint256 public constant SUPER_RARE_FLOOR_ETH = 22 ether;

    event Deployed(string name, address addr);
    event Configured(string name, uint256 value);
    event Skipped(string name);

    error WrongChain(uint256 chainId);
    error NotAdministrator(address sender);
    error MissingConfig(string name);
    error InvalidConfig(string name, uint256 value);

    function run()
        external
        returns (address accountImplementation, address oracle, address vault, address bridge)
    {
        if (block.chainid != CHAIN_ID) revert WrongChain(block.chainid);
        bool simulation = vm.envOr("EWB_SIMULATE_FUND", false);
        if (simulation) {
            vm.deal(msg.sender, 1 ether);
        } else if (msg.sender != ADMIN) {
            revert NotAdministrator(msg.sender);
        }

        address feed = vm.envOr("EWB_ORACLE_FEED", CHAINLINK_ETH_USD);
        address funding = vm.envOr("EWB_FUNDING_ADDRESS", address(0));
        address guardian = vm.envOr("EWB_GUARDIAN_ADDRESS", address(0));
        uint256 ltvBps = vm.envOr("EWB_LTV_BPS", uint256(8100));
        uint256 maxDeviationBps = vm.envOr("EWB_MAX_DEVIATION_BPS", uint256(500));
        uint256 termSeconds = vm.envOr("EWB_TERM_SECONDS", uint256(365 days));
        uint256 maxPerLockUsdc = vm.envOr("EWB_MAX_PER_LOCK_USDC", uint256(0));

        // The per-lock cap is a lending parameter the owner approves: it has
        // no default and must be supplied explicitly.
        if (maxPerLockUsdc == 0) revert MissingConfig("EWB_MAX_PER_LOCK_USDC");
        if (ltvBps == 0 || ltvBps > 10000) revert InvalidConfig("EWB_LTV_BPS", ltvBps);
        if (maxDeviationBps == 0 || maxDeviationBps > 10000) {
            revert InvalidConfig("EWB_MAX_DEVIATION_BPS", maxDeviationBps);
        }
        if (termSeconds == 0) revert InvalidConfig("EWB_TERM_SECONDS", termSeconds);

        vm.startBroadcast();

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        accountImplementation = address(implementation);
        emit Deployed("EWBTokenBoundAccount", accountImplementation);

        EWBFloorOracleFresh floorOracle = new EWBFloorOracleFresh(feed);
        oracle = address(floorOracle);
        emit Deployed("EWBFloorOracleFresh", oracle);
        floorOracle.setTierFloor(0, EPIC_FLOOR_ETH);
        emit Configured("tierFloor[0]", EPIC_FLOOR_ETH);
        floorOracle.setTierFloor(1, SUPER_RARE_FLOOR_ETH);
        emit Configured("tierFloor[1]", SUPER_RARE_FLOOR_ETH);

        EWBWhaleVaultLifecycle freshVault =
            new EWBWhaleVaultLifecycle(oracle, accountImplementation);
        vault = address(freshVault);
        emit Deployed("EWBWhaleVaultLifecycle", vault);
        if (guardian != address(0) && guardian != ADMIN) {
            freshVault.setGuardian(guardian);
            emit Configured("guardian", uint256(uint160(guardian)));
        } else {
            emit Configured("guardian", uint256(uint160(ADMIN)));
        }

        EWBCreditBridge creditBridge = new EWBCreditBridge();
        bridge = address(creditBridge);
        emit Deployed("EWBCreditBridge", bridge);

        creditBridge.setVault(vault);
        creditBridge.setOracle(oracle);
        creditBridge.setUsdc(USDC);
        if (funding != address(0)) {
            creditBridge.setFundingAddress(funding);
            emit Configured("fundingAddress", uint256(uint160(funding)));
        } else {
            emit Skipped("fundingAddress: setFundingAddress before finance");
        }
        creditBridge.setLtvBps(ltvBps);
        emit Configured("ltvBps", ltvBps);
        creditBridge.setMaxDeviationBps(maxDeviationBps);
        emit Configured("maxDeviationBps", maxDeviationBps);
        creditBridge.setMaxPerLockUsdc(maxPerLockUsdc);
        emit Configured("maxPerLockUsdc", maxPerLockUsdc);
        creditBridge.setTermSeconds(termSeconds);
        emit Configured("termSeconds", termSeconds);

        freshVault.setCreditBridge(bridge);
        emit Configured("vault.creditBridge", uint256(uint160(bridge)));

        vm.stopBroadcast();
    }
}
