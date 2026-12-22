// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./FundingRead.t.sol";
contract LockObservation {
    FundingVm constant vm = FundingVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    event log_named_address(string key,address value);
    event log_named_uint(string key,uint256 value);
    event log_named_bytes(string key,bytes value);
    function read(address a,string memory sig,uint256 id) internal returns(uint256 result) {
        (bool ok,bytes memory data)=a.staticcall(abi.encodeWithSignature(sig,id));
        if(ok && data.length==32){
            result=abi.decode(data,(uint256));
            emit log_named_uint(sig,result);
        } else if(ok && data.length>32) emit log_named_bytes(sig,data);
        else emit log_named_uint(string.concat(sig," unavailable"),1);
    }
    function inspect(address a) internal {
        emit log_named_address("vault",a);
        read(a,"lockCount()",0);
        uint256[3] memory ids=[uint256(9332),9246,8949];
        for(uint256 i; i<3;i++){
            emit log_named_uint("right",ids[i]);
            read(a,"isMintingRightLocked(uint256)",ids[i]);
            read(a,"tokenIdLocked(uint256)",ids[i]);
            uint256 lid=read(a,"tokenIdToLockId(uint256)",ids[i]);
            if(lid!=0) read(a,"getLock(uint256)",lid);
        }
    }
    function testReadExistingLocks() external {
        vm.createSelectFork(vm.envString("FORK_RPC_URL"),vm.envUint("FORK_BLOCK_NUMBER"));
        require(block.chainid==1);
        emit log_named_uint("snapshot",block.number);
        emit log_named_uint("timestamp",block.timestamp);
        inspect(address(bytes20(hex"2e4c26b33ae96823e1c37cdbcb28df0169a2738d")));
        inspect(address(bytes20(hex"7048fdfa11f70b7f4cd08ba5e8f7f299dcb07529")));
        inspect(address(bytes20(hex"7b9fe9a6965f6b4878821ee2bbeE84c641639a08")));
    }
}