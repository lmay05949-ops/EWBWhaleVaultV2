// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "../contracts/EWBCollectiveLockGate.sol";
import "../contracts/EWBTokenBoundAccount.sol";

interface ForkOnlyVm {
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

    function testLegacyReadiness() external {
        emit log_named_address("vault owner", old.owner());
        emit log_named_address("oracle", old.oracle());
        emit log_named_uint("tiers frozen", old.tiersLocked() ? 1 : 0);
        for (uint256 i; i < 3; i++) {
            emit log_named_uint("ID", ids[i]);
            emit log_named_address("holder", IERC721OwnerOfFresh(COLLECTION).ownerOf(ids[i]));
            (uint8 tier, bool assigned) = old.tokenTiers(ids[i]);
            emit log_named_uint("assigned", assigned ? 1 : 0);
            emit log_named_uint("tier", tier);
            emit log_named_uint("locked", old.isMintingRightLocked(ids[i]) ? 1 : 0);
        }
        try old.calculateFaceValue(ids) returns (uint256 face, uint256 usd) {
            emit log_named_uint("wei face", face);
            emit log_named_uint("USD raw", usd);
        } catch (bytes memory reason) {
            emit log_bytes(reason);
        }
        vm.startPrank(OWNER);
        uint256 id = old.lockMintingRights(ids, purpose, 0);
        (, uint256 f,, uint256 start, uint256 end, bool active,) = old.getLock(id);
        emit log_named_uint("expiry", end);
        (bool early,) = address(old).call(abi.encodeCall(old.unlockMintingRights, (id)));
        emit log_named_uint("early unlock succeeded", early ? 1 : 0);
        require(!early && active && f == 652 ether && end == start + 730 days, "incompatible lock");
    }

    function testFreshRecordOnly() external {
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
        uint256 id = a.lockMintingRights(ids, purpose, 0);
        (, uint256 f,, uint256 start, uint256 end, bool active,) = a.getLock(id);
        require(active && a.lockBound(id) && f == 652 ether && start == block.timestamp && end == start + 730 days);
        for (uint256 i; i < 3; i++) {
            require(a.isMintingRightLocked(ids[i]) && a.tokenIdToLockId(ids[i]) == id);
        }
        require(!g.confirmed(), "unverified record certified");
    }
}
