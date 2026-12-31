// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedRightsVault as Vault} from "../contracts/EWBUnmintedRightsVault.sol";
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";
import {VmPair} from "./DualApproval.t.sol";

contract FakeRecorder {
    address public provider;
    address public authority;
    mapping(uint256 => uint256) public outstandingByLock;

    constructor(address authority_, address provider_) {
        authority = authority_;
        provider = provider_;
    }
}

/// @notice Deed-only deployment (no facility recorder wired) must still be able
///         to release the deed after maturity with zero debt and let Ballet
///         unlock the vault; a configured recorder stays fail-closed.
contract DeedOnlyReleaseTest {
    VmPair constant vm = VmPair(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant B = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant N = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant O = address(0x2222);
    address constant R = 0x000000006551c19487814612e58FE06813775758;
    bytes32 constant DEED = keccak256("deed-only fixture v1");
    Vault vault;
    Authority authority;
    address impl;

    function deploy(string memory artifact, bytes memory args) internal returns (address deployed) {
        bytes memory code = abi.encodePacked(vm.getCode(artifact), args);
        assembly { deployed := create(0, add(code, 32), mload(code)) }
        require(deployed.code.length > 0);
    }

    function unminted(uint256 id) internal {
        vm.mockCallRevert(
            N,
            abi.encodeWithSignature("ownerOf(uint256)", id),
            abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token")
        );
    }

    function account(uint256 id) internal returns (TBA result) {
        unminted(id);
        address proxy = address(uint160(0x10000 + id));
        vm.etch(
            proxy,
            abi.encodePacked(
                hex"363d3d373d3d3d363d73",
                impl,
                hex"5af43d82803e903d91602b57fd5bf3",
                abi.encode(bytes32(0), uint256(1), N, id)
            )
        );
        vm.mockCall(
            R,
            abi.encodeWithSignature("account(address,bytes32,uint256,address,uint256)", impl, bytes32(0), 1, N, id),
            abi.encode(proxy)
        );
        vm.prank(B);
        authority.setAuthority(id);
        return TBA(payable(proxy));
    }

    function setUp() public {
        vm.chainId(1);
        vm.etch(N, hex"00");
        vm.etch(O, hex"00");
        vm.mockCall(O, abi.encodeWithSignature("getETHUSDPrice()"), abi.encode(1500 ether));
        vm.mockCall(O, abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        unminted(761);
        unminted(871);
        vault = Vault(deploy("EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault", abi.encode(O)));
        impl = deploy("EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount", "");
        authority = Authority(
            deploy("EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", abi.encode(impl, address(vault)))
        );
        vm.prank(B);
        authority.setImplementationApproval(impl, true);
        vm.mockCall(authority.ORACLE(), abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        // Deliberately no setRecorder: this is the deed-only deployment.
    }

    function ids() internal pure returns (uint256[] memory out) {
        out = new uint256[](2);
        out[0] = 761;
        out[1] = 871;
    }

    function fullSequence() internal returns (TBA a, TBA b) {
        a = account(761);
        b = account(871);
        vm.prank(B);
        vault.setDeedAuthority(address(authority));
        vm.prank(B);
        a.configureDeedRole(address(authority), B);
        vm.prank(B);
        b.configureDeedRole(address(authority), B);
        vm.prank(B);
        authority.approveDeedByController(DEED, 761);
        vm.prank(B);
        authority.approveDeedByController(DEED, 871);
        vm.prank(B);
        vault.lockDeedRights(
            ids(), "EWB minting-rights deed: unminted rights 761 and 871, 630 ETH, 730 days", block.timestamp + 730 days
        );
        vm.prank(B);
        authority.bindLock(1, DEED);
    }

    function testDeedOnlySequenceAndZeroDebtReleaseWithoutRecorder() public {
        (TBA a, TBA b) = fullSequence();
        require(authority.recorder() == address(0), "no recorder wired");
        require(authority.locked() && authority.enforced(block.timestamp), "deed enforced");
        require(a.deedAuthority() == address(authority) && b.deedSigner() == B, "roles configured");
        require(authority.oracleFloorEth() == 4.29 ether && authority.deedValueEth() == 630 ether, "face vs floor");

        // Duplicate pledge is refused.
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.RightAlreadyLocked.selector, 761));
        vault.lockDeedRights(ids(), "second deed", block.timestamp + 730 days);

        // Early unlock and early release both revert.
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.LockNotExpired.selector, 1, block.timestamp + 730 days));
        vault.unlockDeedRights(1);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Authority.NotMatured.selector, block.timestamp + 730 days));
        authority.release();

        vm.warp(block.timestamp + 730 days);
        // Expiry reached, but the authority is still locked: vault refuses.
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.LockNotExpired.selector, 1, block.timestamp));
        vault.unlockDeedRights(1);

        // No recorder was ever wired, so no facility debt can exist: release
        // succeeds at maturity instead of locking the rights forever.
        vm.prank(B);
        authority.release();
        require(!authority.locked(), "released without recorder");
        require(!authority.enforced(block.timestamp), "enforcement ended");

        vm.prank(B);
        vault.unlockDeedRights(1);
        require(!vault.isMintingRightLocked(761) && !vault.isMintingRightLocked(871), "unlocked");
    }

    function testReplaceRecorderBeforeAnyDraw() public {
        fullSequence();
        FakeRecorder first = new FakeRecorder(address(authority), address(0x1111));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x1111)), abi.encode(0)
        );
        vm.prank(B);
        authority.setRecorder(address(first));
        require(authority.recorder() == address(first) && authority.provider() == address(0x1111));

        FakeRecorder second = new FakeRecorder(address(authority), address(0x2222));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x1111)), abi.encode(0)
        );
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(0)
        );
        vm.prank(B);
        authority.replaceRecorder(address(second));
        require(authority.recorder() == address(second) && authority.provider() == address(0x2222));

        // Only Ballet may replace.
        vm.expectRevert(Authority.NotOwner.selector);
        authority.replaceRecorder(address(first));

        // A replacement with a foreign authority is refused.
        FakeRecorder foreign = new FakeRecorder(address(0xBEEF), address(0x3333));
        vm.prank(B);
        vm.expectRevert(Authority.InvalidState.selector);
        authority.replaceRecorder(address(foreign));
    }

    function testReplaceRecorderRefusedAfterRecordedDraw() public {
        fullSequence();
        FakeRecorder first = new FakeRecorder(address(authority), address(0x1111));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x1111)), abi.encode(0)
        );
        vm.prank(B);
        authority.setRecorder(address(first));

        // One recorded draw fixes the recorder forever.
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x1111)), abi.encode(1 ether)
        );
        vm.prank(address(first));
        authority.recordDraw(1 ether, 0);
        require(authority.drawnWeth() == 1 ether);

        FakeRecorder second = new FakeRecorder(address(authority), address(0x2222));
        vm.prank(B);
        vm.expectRevert(Authority.InvalidState.selector);
        authority.replaceRecorder(address(second));
    }

    function testReplaceRecorderRequiresExistingRecorder() public {
        FakeRecorder first = new FakeRecorder(address(authority), address(0x1111));
        vm.prank(B);
        vm.expectRevert(Authority.InvalidState.selector);
        authority.replaceRecorder(address(first));
    }
}
