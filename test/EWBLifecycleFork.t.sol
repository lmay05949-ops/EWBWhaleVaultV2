// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBWhaleVaultLifecycle.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBCreditBridge.sol";
import "../contracts/EWBTokenBoundAccount.sol";
import {DeedGateMock} from "./DeedGateMock.sol";

interface VmLifecycleFork {
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function deal(address who, uint256 balance) external;
    function expectPartialRevert(bytes4 selector) external;
}

interface IERC721LifecycleFork {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IERC20LifecycleFork {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IERC6551RegistryLifecycleFork {
    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external view returns (address);

    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

/// @notice Mainnet-fork integration test of the lifecycle vault with the real
///         canonical ERC-6551 registry, the real EWB collection, the real WETH,
///         the real USDC and the real Chainlink ETH/USD feed: reserve, bind
///         token 4283 with its account lien, finance 1 USDC through the real
///         bridge, repay, early unlock reverts, then the lien is released and
///         the unlock succeeds after 365 days. State-driven: it only runs when
///         the admin wallet owns token 4283 at the fork block, and skips
///         (returns) when the fork RPC is not set. Nothing is broadcast.
contract EWBLifecycleForkTest {
    VmLifecycleFork private constant vm =
        VmLifecycleFork(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function testForkBind4283WithLienFinanceRepayAndUnlock() public {
        if (!_fork()) return;
        address holder;
        try IERC721LifecycleFork(COLLECTION).ownerOf(4283) returns (address h) {
            holder = h;
        } catch {
            return;
        }
        if (holder != OWNER) return; // only when the admin wallet holds 4283

        EWBFloorOracleFresh oracle =
            new EWBFloorOracleFresh(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);
        vm.prank(OWNER);
        oracle.setChainlinkMaxAge(30 days);

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        EWBWhaleVaultLifecycle vault =
            new EWBWhaleVaultLifecycle(address(oracle), address(implementation));
        EWBCreditBridge bridge = new EWBCreditBridge();

        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(USDC);
        bridge.setFundingAddress(OWNER);
        bridge.setMaxPerLockUsdc(200_000e6);
        bridge.setLtvBps(8100);
        bridge.setMaxDeviationBps(500);
        bridge.setTermSeconds(365 days);
        DeedGateMock deed = new DeedGateMock();
        deed.setVault(address(vault));
        bridge.setDeedAuthority(address(deed));
        vm.prank(OWNER);
        vault.setCreditBridge(address(bridge));

        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = 4283;
        tiers[0] = 1;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(1, "EWB right 4283", 0);

        address account = IERC6551RegistryLifecycleFork(0x000000006551c19487814612e58FE06813775758)
            .createAccount(address(implementation), bytes32(0), 1, COLLECTION, 4283);
        require(account.code.length != 0, "account has no code on the fork");
        vm.deal(account, 22 ether);
        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account)).execute(
            WETH,
            22 ether,
            abi.encodeWithSelector(bytes4(keccak256("deposit()"))),
            0
        );
        require(IERC20LifecycleFork(WETH).balanceOf(account) == 22 ether, "weth backing");

        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account)).setLien(address(vault), 22 ether);
        require(
            EWBTokenBoundAccount(payable(account)).lienWETH() == 22 ether,
            "lien not installed"
        );

        vm.prank(OWNER);
        vault.bindRight(lockId, 4283);
        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Bound,
            "not bound on the fork"
        );

        vm.prank(OWNER);
        IERC20LifecycleFork(USDC).approve(address(bridge), 1e6);
        uint256 loanId = bridge.finance(lockId, address(0xBEEF), 1e6);
        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed,
            "not financed on the fork"
        );

        vm.prank(address(0xBEEF));
        IERC20LifecycleFork(USDC).approve(address(bridge), 1e6);
        vm.prank(address(0xBEEF));
        bridge.repay(loanId, 1e6);
        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Repaid,
            "not repaid on the fork"
        );

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotElapsed.selector);
        vault.unlockMintingRights(lockId);

        vm.warp(block.timestamp + 365 days);
        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked,
            "not unlocked on the fork"
        );
        require(vault.totalLockedFaceETH() == 0, "face not released on the fork");
        require(!vault.isMintingRightLocked(4283), "token not freed on the fork");
    }
}
