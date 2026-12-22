// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "../contracts/EWBCollectiveLockGate.sol";
import "../contracts/EWBTokenBoundAccount.sol";

import "../contracts/EWBRightsInspection.sol";

contract CallWitness {
    address public last;

    function observe() external {
        last = msg.sender;
    }
}

interface ForkOnlyVm {
    function warp(uint256) external;
    function expectRevert(bytes calldata) external;
    function envString(string calldata) external returns (string memory);
    function envUint(string calldata) external returns (uint256);
    function createSelectFork(string calldata, uint256) external returns (uint256);
    function startPrank(address) external;
}

interface ExistingVault {
    function owner() external view returns (address);
    function tiersLocked() external view returns (bool);
    function oracle() external view returns (address);
    function tokenTiers(uint256) external view returns (uint8, bool);
    function isMintingRightLocked(uint256) external view returns (bool);
    function calculateFaceValue(uint256[] calldata) external view returns (uint256, uint256);
    function lockMintingRights(uint256[] calldata, string calldata, uint256) external returns (uint256);
    function getLock(uint256)
        external
        view
        returns (uint256[] memory, uint256, uint256, uint256, uint256, bool, string memory);
    function unlockMintingRights(uint256) external;
}

contract CollectiveReadiness {
    event log_named_uint(string key, uint256 val);
    event log_named_address(string key, address val);
    event log_bytes(bytes data);
    ForkOnlyVm constant vm = ForkOnlyVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    ExistingVault constant old = ExistingVault(0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529);
    string constant purpose = "EWB Collective ERC6551 Rights Escrow";
    uint256[] ids;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_RPC_URL"), vm.envUint("FORK_BLOCK_NUMBER"));
        require(block.chainid == 1);
        ids.push(9332);
        ids.push(9246);
        ids.push(8949);
        emit log_named_uint("fork block", block.number);
    }

    function testLegacyRejectsUnassignedRights() external {
        require(old.owner() == OWNER && old.tiersLocked());
        for (uint256 i; i < 3; i++) {
            (, bool assigned) = old.tokenTiers(ids[i]);
            require(!assigned && !old.isMintingRightLocked(ids[i]));
        }
        vm.startPrank(OWNER);
        vm.expectRevert(abi.encodeWithSignature("TierNotAssigned(uint256)", uint256(9332)));
        old.lockMintingRights(ids, purpose, 0);
    }

    function inspectLocked(EWBCollectiveLockGate gate, bool guard) internal {
        EWBRightsInspection.Report memory r = new EWBRightsInspection().inspect(gate);
        require(r.exactScope && !r.gateConfirmed && r.bridgeLinked == guard);
        require(!r.claimsERC721 && !r.claimsERC1155);
        CallWitness witness = new CallWitness();
        for (uint256 i; i < 3; i++) {
            require(r.holders[i] == OWNER && r.signers[i] == address(0));
            EWBTokenBoundAccount(payable(r.accounts[i]))
                .execute(address(witness), 0, abi.encodeCall(witness.observe, ()), 0);
            require(witness.last() == r.accounts[i]);
            emit log_named_uint("Owner can call harmless witness via locked TBA", ids[i]);
        }
        emit log_named_uint("Vault advertises ERC721 or ERC1155", r.claimsERC721 || r.claimsERC1155 ? 1 : 0);
        emit log_named_uint("Enforcement gate", r.gateConfirmed ? 1 : 0);
    }

    function testExactlyThree() external {
        checkLock(false);
    }

    function testDebtGuardWithMockBridge() external {
        checkLock(true);
    }

    function checkLock(bool guard) internal {
        EWBFloorOracleFresh o = new EWBFloorOracleFresh(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        address impl = address(new EWBTokenBoundAccount());
        EWBWhaleVaultFresh a = new EWBWhaleVaultFresh(address(o), impl);
        EWBCollectiveLockGate g = new EWBCollectiveLockGate(address(a));
        vm.startPrank(OWNER);
        o.setTierFloor(0, 315 ether);
        o.setTierFloor(1, 22 ether);
        emit log_named_uint("ETH USD raw", o.getETHUSDPrice());
        uint8[] memory tiers = new uint8[](3);
        tiers[2] = 1;
        a.setTokenTiers(ids, tiers);
        a.lockTiers();
        for (uint256 i; i < 3; i++) {
            require(IERC721OwnerOfFresh(COLLECTION).ownerOf(ids[i]) == OWNER);
            address account = IERC6551RegistryFresh(a.REGISTRY()).createAccount(impl, bytes32(0), 1, COLLECTION, ids[i]);
            require(EWBTokenBoundAccount(payable(account)).owner() == OWNER);
        }
        TestExposure bridge = new TestExposure(address(a));
        if (guard) a.setCreditBridge(address(bridge));
        uint256 id = a.lockMintingRights(ids, purpose, 0);
        (uint256[] memory recorded, uint256 f,, uint256 start, uint256 end, bool active,) = a.getLock(id);
        require(active && a.lockBound(id) && f == 652 ether && start == block.timestamp && end == start + 730 days);
        for (uint256 i; i < 3; i++) {
            require(a.isMintingRightLocked(ids[i]) && a.tokenIdToLockId(ids[i]) == id);
        }
        require(recorded.length == 3 && a.lockCount() == 1 && a.totalLockedFaceETH() == 652 ether);
        for (uint256 i; i < 3; i++) {
            require(recorded[i] == ids[i] && IERC721OwnerOfFresh(COLLECTION).ownerOf(ids[i]) == OWNER);
            emit log_named_uint("locked, still owned by Ballet", ids[i]);
        }
        require(!a.isMintingRightLocked(4283) && !a.isMintingRightLocked(5919) && !a.isMintingRightLocked(6037));
        emit log_named_uint("fork lock ID", id);
        emit log_named_uint("face wei", f);
        emit log_named_uint("start", start);
        emit log_named_uint("expiry", end);
        inspectLocked(g, guard);
        require(!g.confirmed(), "unverified record certified");
        vm.expectRevert(abi.encodeWithSelector(EWBWhaleVaultFresh.TokenIdAlreadyLocked.selector, uint256(9332)));
        a.lockMintingRights(ids, purpose, 0);
        vm.warp(end - 1);
        vm.expectRevert(abi.encodeWithSelector(EWBWhaleVaultFresh.LockNotExpired.selector, id, end));
        a.unlockMintingRights(id);
        if (guard) {
            vm.warp(end);
            bridge.setExposure(1);
            vm.expectRevert(abi.encodeWithSelector(EWBWhaleVaultFresh.DebtOutstanding.selector, id, uint256(1)));
            a.unlockMintingRights(id);
            for (uint256 i; i < 3; i++) {
                require(a.isMintingRightLocked(ids[i]));
            }
            bridge.setExposure(0);
            a.unlockMintingRights(id);
            for (uint256 i; i < 3; i++) {
                require(!a.isMintingRightLocked(ids[i]));
            }
        }
    }
}

contract TestExposure {
    address public immutable whaleVault;
    uint256 exposure;

    constructor(address vault) {
        whaleVault = vault;
    }

    function setExposure(uint256 amount) external {
        exposure = amount;
    }

    function deployedForLock(uint256) external view returns (uint256) {
        return exposure;
    }
    function onLock(uint256, uint256) external {}
    function onUnlock(uint256) external {}
}

