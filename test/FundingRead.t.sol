// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
interface FundingVm {
    function envString(string calldata) external returns(string memory);
    function envUint(string calldata) external returns(uint256);
    function createSelectFork(string calldata,uint256) external returns(uint256);
}
interface FundingUSDC {
    function balanceOf(address) external view returns(uint256);
    function allowance(address,address) external view returns(uint256);
}
contract FundingRead {
    FundingVm constant vm = FundingVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    FundingUSDC constant usdc = FundingUSDC(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);
    event log_named_address(string key,address value);
    event log_named_uint(string key,uint256 value);
    function inspect(address bridge) internal {
        emit log_named_address("examined",bridge);
        emit log_named_uint("balance microUSDC",usdc.balanceOf(bridge));
        (bool ok,bytes memory data)=bridge.staticcall(abi.encodeWithSignature("fundingAddress()"));
        if(!ok || data.length!=32) {emit log_named_uint("funding getter unavailable",1);return;}
        address source=abi.decode(data,(address));
        emit log_named_address("funding source",source);
        if(source!=address(0)){
            emit log_named_uint("source microUSDC",usdc.balanceOf(source));
            emit log_named_uint("allowance microUSDC",usdc.allowance(source,bridge));
        }
    }
    function testFundingRead() external {
        vm.createSelectFork(vm.envString("FORK_RPC_URL"),vm.envUint("FORK_BLOCK_NUMBER"));
        require(block.chainid==1);
        emit log_named_uint("snapshot",block.number);
        emit log_named_uint("Ballet microUSDC",usdc.balanceOf(0xc82A59594560A3010F336ebe2e9CC4794DCD46cf));
        inspect(address(bytes20(hex"b4145e014a8338531f136fe73ecfed0dd452ba57")));
        inspect(address(bytes20(hex"2e4c26b33ae96823e1c37cdbcb28df0169a2738d")));
        inspect(address(bytes20(hex"7048fdfa11f70b7f4cd08ba5e8f7f299dcb07529")));
        inspect(address(bytes20(hex"7b9fe9a6965f6b4878821ee2bbeE84c641639a08")));
    }
}