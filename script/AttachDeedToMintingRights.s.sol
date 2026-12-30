// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBUnmintedDeedAccount.sol";
import "../contracts/EWBMintingRightsAuthority.sol";
import "../contracts/EWBUnmintedRightsVault.sol";

interface VmDeedAttach {
    function startBroadcast() external;
    function stopBroadcast() external;
}

interface IERC6551RegistryAttach {
    function account(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        external
        view
        returns (address);

    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

/// @title AttachDeedToMintingRights
/// @notice Broadcast helper that attaches the ERC-6551 deed to minting rights
///         #761 and #871 on Ethereum Mainnet (chain 1) from the administrator
///         wallet `0xc82A…46cf`:
///         1. deploy the fresh tiered floor oracle `EWBFloorOracleFresh` with
///            the Chainlink ETH/USD feed, and switch on its tier floors
///            (tier 0 = 315 ETH for the deed rights, tier 1 = 22 ETH);
///         2. deploy the certified `EWBUnmintedDeedAccount` implementation if
///            the predicted nonce-714 address has no code yet (otherwise reuse
///            the code already deployed there);
///         3. deploy `EWBUnmintedRightsVault(oracle)` — the new compatible
///            WhaleVault for the unminted rights (WhaleVault V1 `0x7048…` and
///            every frozen tier stay untouched);
///         4. deploy `EWBMintingRightsAuthority(implementation, vault)`;
///         5. create the two ERC-6551 accounts through the canonical registry;
///         6. approve the implementation, register both rights, configure the
///            deed role on both accounts, wire the vault to the authority,
///            lock rights #761/#871 for 731 days, approve the deed for both
///            rights and bind the lock to the deed.
/// @dev Run through `.github/workflows/attach-deed-to-minting-rights.yml`;
///      the workflow verifies every cross-link and runtime hash on chain.
contract AttachDeedToMintingRights {
    VmDeedAttach private constant vm =
        VmDeedAttach(address(uint160(uint256(keccak256("hevm cheat code")))));

    address public constant ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant CHAINLINK_ETH_USD = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant IMPLEMENTATION_CANDIDATE = 0x699447D81919e2644a98BAeeFF28E8f4C71B38df;
    bytes32 public constant DEED_ID = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    uint256 public constant FACE_PER_RIGHT = 315 ether;
    uint256 public constant SUPER_RARE_FLOOR = 22 ether;
    uint256 public constant TERM_WITH_MARGIN = 730 days + 1 days;
    string public constant PURPOSE =
        "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days";

    error WrongChain(uint256 chainId);
    error NotAdministrator(address sender);
    error OracleFloorNotSet(uint256 floorEth);
    error OraclePriceZero();
    error UnexpectedAccount(address expected, address actual);
    error DeedNotEnforced();

    event DeedAttached(
        address indexed oracle,
        address indexed implementation,
        address indexed vault,
        address authority,
        address account761,
        address account871,
        uint256 lockId,
        uint256 expiresAt
    );

    function run()
        external
        returns (
            address oracle,
            address implementation,
            address vault,
            address authority,
            uint256 lockId,
            uint256 expiresAt
        )
    {
        if (block.chainid != 1) revert WrongChain(block.chainid);
        if (msg.sender != ADMIN) revert NotAdministrator(msg.sender);

        bool needImplementation = IMPLEMENTATION_CANDIDATE.code.length == 0;

        vm.startBroadcast();
        EWBFloorOracleFresh floorOracle = new EWBFloorOracleFresh(CHAINLINK_ETH_USD);
        oracle = address(floorOracle);
        floorOracle.setTierFloor(0, FACE_PER_RIGHT);
        floorOracle.setTierFloor(1, SUPER_RARE_FLOOR);

        if (needImplementation) {
            implementation = address(new EWBUnmintedDeedAccount());
        } else {
            implementation = IMPLEMENTATION_CANDIDATE;
        }

        EWBUnmintedRightsVault deedVault = new EWBUnmintedRightsVault(oracle);
        vault = address(deedVault);
        EWBMintingRightsAuthority deedAuthority = new EWBMintingRightsAuthority(implementation, vault);
        authority = address(deedAuthority);

        IERC6551RegistryAttach registry = IERC6551RegistryAttach(REGISTRY);
        address expected761 = registry.account(implementation, bytes32(0), 1, NFT, 761);
        address expected871 = registry.account(implementation, bytes32(0), 1, NFT, 871);
        address account761 = registry.createAccount(implementation, bytes32(0), 1, NFT, 761);
        address account871 = registry.createAccount(implementation, bytes32(0), 1, NFT, 871);
        if (account761 != expected761) revert UnexpectedAccount(expected761, account761);
        if (account871 != expected871) revert UnexpectedAccount(expected871, account871);

        deedAuthority.setImplementationApproval(implementation, true);
        deedAuthority.setAuthority(761);
        deedAuthority.setAuthority(871);
        EWBUnmintedDeedAccount(payable(account761)).configureDeedRole(authority, ADMIN);
        EWBUnmintedDeedAccount(payable(account871)).configureDeedRole(authority, ADMIN);
        deedVault.setDeedAuthority(authority);

        uint256[] memory ids = new uint256[](2);
        ids[0] = 761;
        ids[1] = 871;
        expiresAt = block.timestamp + TERM_WITH_MARGIN;
        lockId = deedVault.lockDeedRights(ids, PURPOSE, expiresAt);

        deedAuthority.approveDeedByController(DEED_ID, 761);
        deedAuthority.approveDeedByController(DEED_ID, 871);
        deedAuthority.bindLock(lockId, DEED_ID);
        vm.stopBroadcast();

        if (floorOracle.getFloorPriceETH() != FACE_PER_RIGHT) revert OracleFloorNotSet(floorOracle.getFloorPriceETH());
        if (floorOracle.getETHUSDPrice() == 0) revert OraclePriceZero();
        if (!deedAuthority.enforced(block.timestamp)) revert DeedNotEnforced();
        emit DeedAttached(oracle, implementation, vault, authority, account761, account871, lockId, expiresAt);
    }
}
