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

    function setOutstanding(uint256 lockId, uint256 amount) external {
        outstandingByLock[lockId] = amount;
    }
}

/// @notice Deed-only deployment (no facility recorder wired) must still be able
///         to release the deed after maturity with zero debt and let Ballet
///         unlock the vault; a configured recorder stays fail-closed. The full
///         sequence runs in the exact production manifest order and with the
///         production deed ID.
contract DeedOnlyReleaseTest {
    VmPair constant vm = VmPair(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant B = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant N = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant O = address(0x2222);
    address constant R = 0x000000006551c19487814612e58FE06813775758;
    address constant ORACLE = 0x5A82A37899219f58cBd21D7F1873554eb5A21bEe;
    bytes32 constant DEED = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    string constant PURPOSE =
        "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days";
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

    function makeAccount(uint256 id) internal returns (TBA result) {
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
        return TBA(payable(proxy));
    }

    function setUp() public {
        vm.chainId(1);
        vm.etch(N, hex"00");
        vm.etch(O, hex"00");
        vm.mockCall(O, abi.encodeWithSignature("getETHUSDPrice()"), abi.encode(1500 ether));
        vm.mockCall(O, abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        vm.mockCall(ORACLE, abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        // Steps 1-3 of the production manifest: implementation, vault, authority.
        impl = deploy("EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount", "");
        vault = Vault(deploy("EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault", abi.encode(O)));
        authority = Authority(
            deploy("EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", abi.encode(impl, address(vault)))
        );
        // Deliberately no setRecorder: this is the deed-only deployment.
    }

    function ids() internal pure returns (uint256[] memory out) {
        out = new uint256[](2);
        out[0] = 761;
        out[1] = 871;
    }

    /// @notice Exact order of the 15-step deed-only manifest: accounts,
    ///         approval, authorities, roles, vault wiring, lock, deed approvals,
    ///         bind. No recorder is wired.
    function fullSequence() internal returns (TBA a, TBA b) {
        a = makeAccount(761); // step 4
        b = makeAccount(871); // step 5
        vm.prank(B);
        authority.setImplementationApproval(impl, true); // step 6
        vm.prank(B);
        authority.setAuthority(761); // step 7
        vm.prank(B);
        authority.setAuthority(871); // step 8
        vm.prank(B);
        a.configureDeedRole(address(authority), B); // step 9
        vm.prank(B);
        b.configureDeedRole(address(authority), B); // step 10
        vm.prank(B);
        vault.setDeedAuthority(address(authority)); // step 11
        vm.prank(B);
        uint256 lockId = vault.lockDeedRights(ids(), PURPOSE, block.timestamp + 730 days); // step 12
        require(lockId == 1, "lock id");
        vm.prank(B);
        authority.approveDeedByController(DEED, 761); // step 13
        vm.prank(B);
        authority.approveDeedByController(DEED, 871); // step 14
        vm.prank(B);
        authority.bindLock(lockId, DEED); // step 15
    }

    function testProductionDeedIdDerivation() public {
        bytes32 derived = keccak256(
            abi.encode(
                keccak256("EWB_MINTING_RIGHTS_DEED_V1"),
                uint256(1),
                B,
                N,
                uint256(761),
                uint256(871),
                uint256(315 ether),
                uint256(630 ether),
                uint256(730 days),
                uint256(20 ether)
            )
        );
        require(derived == DEED, "deed id derivation");
    }

    function testDeedOnlySequenceAndZeroDebtReleaseWithoutRecorder() public {
        (TBA a, TBA b) = fullSequence();
        require(authority.recorder() == address(0), "no recorder wired");
        require(authority.locked() && authority.enforced(block.timestamp), "deed enforced");
        require(a.deedAuthority() == address(authority) && b.deedSigner() == B, "roles configured");
        require(authority.oracleFloorEth() == 4.29 ether && authority.deedValueEth() == 630 ether, "face vs floor");
        require(authority.deedHash() == DEED, "production deed");
        (uint256[] memory locked, uint256 face,,,, bool active,) = vault.getLock(1);
        require(locked.length == 2 && face == 630 ether && active, "vault lock");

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

    function testReplaceRecorderRefusedWhileUsdcOutstanding() public {
        fullSequence();
        FakeRecorder first = new FakeRecorder(address(authority), address(0x1111));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x1111)), abi.encode(0)
        );
        vm.prank(B);
        authority.setRecorder(address(first));
        first.setOutstanding(1, 5_000e6);
        FakeRecorder second = new FakeRecorder(address(authority), address(0x2222));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(0)
        );
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcOutstanding.selector, 5_000e6));
        authority.replaceRecorder(address(second));
        require(authority.recorder() == address(first));
    }

    function testReplaceRecorderRefusedWhenNewRecorderHasObligation() public {
        fullSequence();
        FakeRecorder first = new FakeRecorder(address(authority), address(0x1111));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x1111)), abi.encode(0)
        );
        vm.prank(B);
        authority.setRecorder(address(first));
        FakeRecorder second = new FakeRecorder(address(authority), address(0x2222));
        second.setOutstanding(1, 1_000e6);
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(0)
        );
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcOutstanding.selector, 1_000e6));
        authority.replaceRecorder(address(second));
        require(authority.recorder() == address(first));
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
