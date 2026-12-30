// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBUnmintedDeedAccount.sol";

interface VmDeedAccountDeploy {
    function startBroadcast() external;
    function stopBroadcast() external;
}

/// @title DeployDeedAccount
/// @notice Broadcast helper for step 1 of the deed-only manifest: deploy the
///         certified `EWBUnmintedDeedAccount` implementation from the
///         administrator wallet `0xc82A…46cf` on Ethereum Mainnet.
/// @dev Run through `.github/workflows/deploy-deed-account.yml` (or locally):
///      `forge script script/DeployDeedAccount.s.sol:DeployDeedAccount \
///        --rpc-url <MAINNET> --private-key $ADMIN_PRIVATE_KEY --broadcast`
///      The script fails closed if the chain is not 1, the sender is not the
///      administrator, the expected CREATE address already has code, or the
///      CREATE lands anywhere other than the predicted address at nonce 714.
contract DeployDeedAccount {
    VmDeedAccountDeploy private constant vm =
        VmDeedAccountDeploy(address(uint160(uint256(keccak256("hevm cheat code")))));

    address public constant ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    /// @notice CREATE(ADMIN, nonce 714) for EWBUnmintedDeedAccount().
    address public constant EXPECTED = 0x699447D81919e2644a98BAeeFF28E8f4C71B38df;

    error WrongChain(uint256 chainId);
    error NotAdministrator(address sender);
    error AlreadyDeployed(address implementation);
    error UnexpectedAddress(address expected, address actual);

    event Deployed(address indexed implementation);

    function run() external returns (address implementation) {
        if (block.chainid != 1) revert WrongChain(block.chainid);
        if (msg.sender != ADMIN) revert NotAdministrator(msg.sender);
        if (EXPECTED.code.length != 0) revert AlreadyDeployed(EXPECTED);

        vm.startBroadcast();
        implementation = address(new EWBUnmintedDeedAccount());
        vm.stopBroadcast();

        if (implementation != EXPECTED) revert UnexpectedAddress(EXPECTED, implementation);
        emit Deployed(implementation);
    }
}
