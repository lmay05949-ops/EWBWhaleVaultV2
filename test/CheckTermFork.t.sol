// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./FundingRead.t.sol";
interface SimVm { function mockCall(address,bytes calldata,bytes calldata) external; function prank(address) external; }
contract CheckTermFork {
    FundingVm constant vm = FundingVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant owner=0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant vault=0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;
    event log_named_uint(string key,uint256 value);
    event log_named_bytes(string key,bytes value);
    event log_named_address(string key,address value);
    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_RPC_URL"),vm.envUint("FORK_BLOCK_NUMBER"));
        require(block.chainid==1);
        emit log_named_uint("fork block",block.number);
    }
    function read(string memory sig,uint256 id) internal returns(uint256 n){
        (bool ok,bytes memory data)=vault.staticcall(abi.encodeWithSignature(sig,id));
        if(ok && data.length==64) emit log_named_bytes(sig,data); else if(!ok || data.length!=32) emit log_named_bytes(string.concat(sig," failed"),data);
        else { n=abi.decode(data,(uint256)); emit log_named_uint(sig,n); }
    }
    function detail(uint256 id) internal {
        emit log_named_uint("record",id);
        (bool ok,bytes memory data)=vault.staticcall(abi.encodeWithSignature("getLock(uint256)",id));
        if(!ok||data.length<224){emit log_named_bytes("unreadable",data);return;}
        (uint256[] memory ids,uint256 face,,uint256 start,uint256 expiry,bool active,)=abi.decode(data,(uint256[],uint256,uint256,uint256,uint256,bool,string));
        emit log_named_uint("count",ids.length);
        for(uint256 i;i<ids.length;i++) if(i<5||ids[i]==9332||ids[i]==9246||ids[i]==8949) emit log_named_uint("member",ids[i]);
        emit log_named_uint("face",face);
        emit log_named_uint("locked at",start);
        emit log_named_uint("expiry",expiry);
        emit log_named_uint("active flag",active?1:0);
    }
    function testV2Records() public {
        detail(1); detail(2);
        emit log_named_address("admin",address(uint160(read("owner()",0))));
        emit log_named_address("bridge",address(uint160(read("creditBridge()",0))));
        emit log_named_address("oracle",address(uint160(read("oracle()",0))));
        read("tiersLocked()",0); read("paused()",0);
        read("tokenTiers(uint256)",9332);read("tokenTiers(uint256)",9246);read("tokenTiers(uint256)",8949);
    }
    function simulate(uint256 expiry,bool staged) internal {
        uint256[] memory ids=new uint256[](3);
        ids[0]=9332;ids[1]=9246;ids[2]=8949;
        if(staged){
            uint8[] memory tiers=new uint8[](3);
            tiers[0]=uint8(read("TIER_EPIC_ID()",0));tiers[1]=tiers[0];
            tiers[2]=uint8(read("TIER_SUPER_RARE_ID()",0));
            SimVm(address(vm)).prank(owner);
            (bool set,)=vault.call(abi.encodeWithSignature("setTokenTiers(uint256[],uint8[])",ids,tiers));
            require(set,"tier setup failed");
        }
        emit log_named_uint("required expiry",block.timestamp+730 days);
        SimVm(address(vm)).prank(owner);
        (bool ok,bytes memory result)=vault.call(abi.encodeWithSignature("lockMintingRights(uint256[],string,uint256)",ids,"EWB Collective ERC6551 Rights Escrow",expiry));
        if(!ok||result.length!=32){emit log_named_bytes("lock failed",result);return;}
        uint256 id=abi.decode(result,(uint256));
        detail(id);
        SimVm(address(vm)).prank(owner);
        (ok,result)=vault.call(abi.encodeWithSignature("unlockMintingRights(uint256)",id));
        emit log_named_uint("immediate unlock succeeded",ok?1:0);
        if(!ok) emit log_named_bytes("unlock failure",result);
    }
    // Diagnostic only. A synthetic average isolates expiry behaviour and cannot certify a price.
    function probe(bool synthetic,uint256 expiry) internal {
        address source=address(uint160(read("oracle()",0)));
        (bool ok,bytes memory ret)=source.staticcall(hex"bf4b1990");
        if(ok && ret.length==32) emit log_named_uint("ETH USD raw",abi.decode(ret,(uint256)));
        (ok,ret)=source.staticcall(hex"db71007e");
        if(ok && ret.length==32) emit log_named_uint("floor raw",abi.decode(ret,(uint256)));
        if(synthetic) SimVm(address(vm)).mockCall(source,hex"db71007e",abi.encode(uint256(652 ether)/3));
        simulate(expiry,true);
    }
    function testRealOracleProbe() public {probe(false,0);}
    function testSyntheticTermOnly() public {probe(true,block.timestamp+730 days);}
    function testSyntheticZeroOnly() public {probe(true,0);}
    function testV2StagedZero() public {simulate(0,true);}
    function testV2StagedExplicit() public {simulate(block.timestamp+730 days,true);}
    function testV2Zero() public {simulate(0,false);}
    function testV2Explicit() public {simulate(block.timestamp+730 days,false);}
}