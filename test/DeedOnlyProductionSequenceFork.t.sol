// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedRightsVault as Vault} from "../contracts/EWBUnmintedRightsVault.sol";
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";

interface VmDeedFork {
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
}

interface IDeedForkRegistry {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
    function account(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        external
        view
        returns (address);
}

/// @notice Full 15-step deed-only sequence from the production manifest, run
///         against live Mainnet state at the fork block with the canonical
///         ERC-6551 registry, the real collection (unminted #761/#871) and the
///         real oracle. No recorder is wired; release and vault unlock are
///         exercised after the 730-day term. A fork test changes only the fork;
///         nothing is signed or broadcast.
contract DeedOnlyProductionSequenceForkTest {
    VmDeedFork private constant vm = VmDeedFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    bytes32 private constant DEED = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    string private constant PURPOSE =
        "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days";

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function testProductionSequenceWithLiveRegistryAndZeroDebtRelease() public {
        if (!_fork()) return;
        require(block.chainid == 1, "not Ethereum Mainnet");

        // Steps 1-3: implementation, vault, authority.
        address impl = address(new TBA());
        Vault vault = new Vault(ORACLE);
        Authority authority = new Authority(impl, address(vault));
        require(impl.code.length > 0 && address(vault).code.length > 0 && address(authority).code.length > 0);

        // Steps 4-5: create both ERC-6551 accounts through the live registry.
        vm.prank(OWNER);
        address account761 = IDeedForkRegistry(REGISTRY).createAccount(impl, bytes32(0), 1, NFT, 761);
        vm.prank(OWNER);
        address account871 = IDeedForkRegistry(REGISTRY).createAccount(impl, bytes32(0), 1, NFT, 871);
        require(account761.code.length > 0 && account871.code.length > 0, "account code");
        require(
            IDeedForkRegistry(REGISTRY).account(impl, bytes32(0), 1, NFT, 761) == account761, "registry 761 mismatch"
        );
        (uint256 chainId, address collection, uint256 tokenId) = TBA(payable(account761)).token();
        require(chainId == 1 && collection == NFT && tokenId == 761, "account 761 binding");

        // Step 6: approve the implementation.
        vm.prank(OWNER);
        authority.setImplementationApproval(impl, true);
        // Steps 7-8: bind both rights to their accounts.
        vm.prank(OWNER);
        authority.setAuthority(761);
        vm.prank(OWNER);
        authority.setAuthority(871);
        // Steps 9-10: configure both deed roles with Ballet as validation key.
        vm.prank(OWNER);
        TBA(payable(account761)).configureDeedRole(address(authority), OWNER);
        vm.prank(OWNER);
        TBA(payable(account871)).configureDeedRole(address(authority), OWNER);
        // Step 11: wire the vault to the authority.
        vm.prank(OWNER);
        vault.setDeedAuthority(address(authority));
        // Step 12: lock both unminted rights for the 730-day term.
        uint256[] memory ids = new uint256[](2);
        ids[0] = 761;
        ids[1] = 871;
        vm.prank(OWNER);
        uint256 lockId = vault.lockDeedRights(ids, PURPOSE, block.timestamp + 730 days);
        require(lockId == 1, "lock id");
        // Steps 13-14: Ballet's on-chain deed approvals, per right.
        vm.prank(OWNER);
        authority.approveDeedByController(DEED, 761);
        vm.prank(OWNER);
        authority.approveDeedByController(DEED, 871);
        // Step 15: adopt the real vault lock as the bound deed lock.
        vm.prank(OWNER);
        authority.bindLock(lockId, DEED);

        require(authority.enforced(block.timestamp), "deed not enforced");
        require(authority.deedHash() == DEED, "deed hash");
        require(authority.deedValueEth() == 630 ether, "declared face");
        require(authority.oracleFloorEth() > 0, "oracle floor");
        require(TBA(payable(account761)).deedAuthority() == address(authority), "761 role");
        require(TBA(payable(account871)).deedSigner() == OWNER, "871 role");
        require(authority.recorder() == address(0), "deed-only: no recorder wired");
        require(vault.isMintingRightLocked(761) && vault.isMintingRightLocked(871), "rights locked");

        // Maturity: no recorder was ever wired, so zero-debt release succeeds
        // and the vault can then unlock both rights.
        uint256 expiry = authority.expiresAt();
        vm.warp(expiry);
        vm.prank(OWNER);
        authority.release();
        require(!authority.locked(), "release failed");
        vm.prank(OWNER);
        vault.unlockDeedRights(lockId);
        require(!vault.isMintingRightLocked(761) && !vault.isMintingRightLocked(871), "unlock failed");
    }
}
