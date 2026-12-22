// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface AuditVm {
    function envString(string calldata) external returns (string memory);
    function envUint(string calldata) external returns (uint256);
    function createSelectFork(string calldata, uint256) external returns (uint256);
    function load(address, bytes32) external view returns (bytes32);
}

interface ParentRead {
    function name() external view returns (string memory);
    function ownerOf(uint256 id) external view returns (address);
    function getApproved(uint256 id) external view returns (address);
}

/// Read-only fork observations. No impersonation, no replacement code and no calls to write methods.
contract AuthorityRead {
    AuditVm constant vm = AuditVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant parent = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant ballet = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    event log_named_address(string key, address value);
    event log_named_uint(string key, uint256 value);
    event log_named_bytes32(string key, bytes32 value);
    event log_named_string(string key, string value);

    function slot(string memory key) internal {
        emit log_named_bytes32(key, vm.load(parent, bytes32(uint256(keccak256(bytes(key))) - 1)));
    }

    function readAddress(string memory sig) internal {
        (bool ok, bytes memory ret) = parent.staticcall(abi.encodeWithSignature(sig));
        if (ok && ret.length == 32) emit log_named_address(sig, address(uint160(abi.decode(ret, (uint256)))));
        else emit log_named_string(sig, "no address response");
    }

    function testAuthorityObservations() external {
        vm.createSelectFork(vm.envString("FORK_RPC_URL"), vm.envUint("FORK_BLOCK_NUMBER"));
        require(block.chainid == 1 && parent.code.length != 0);
        emit log_named_uint("block", block.number);
        emit log_named_bytes32("runtime hash", parent.codehash);
        emit log_named_uint("runtime bytes", parent.code.length);
        try ParentRead(parent).name() returns (string memory n) {
            emit log_named_string("collection", n);
        }
            catch {}
        slot("eip1967.proxy.implementation");
        slot("eip1967.proxy.admin");
        slot("eip1967.proxy.beacon");
        readAddress("owner()");
        readAddress("mintingAuthority()");
        readAddress("rightsRegistry()");
        readAddress("implementation()");
        uint256[3] memory ids = [uint256(9332), 9246, 8949];
        for (uint256 i; i < 3; i++) {
            uint256 id = ids[i];
            emit log_named_uint("ID", id);
            address holder = ParentRead(parent).ownerOf(id);
            emit log_named_address("holder", holder);
            require(holder == ballet);
            emit log_named_address("specific approval", ParentRead(parent).getApproved(id));
            (bool ok, bytes memory data) = parent.staticcall(abi.encodeWithSignature("encumbrance(uint256)", id));
            emit log_named_uint("expected encumbrance response", ok && data.length == 96 ? 1 : 0);
            (ok, data) = parent.staticcall(abi.encodeWithSignature("isMintingRightLocked(uint256)", id));
            emit log_named_uint("lock getter response present", ok && data.length == 32 ? 1 : 0);
        }
    }
}
