// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";
import {VmPair} from "./DualApproval.t.sol";

contract UnmintedDeedTest {
    VmPair constant vm = VmPair(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant B = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant N = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant V = address(0x1111);
    address constant R = 0x000000006551c19487814612e58FE06813775758;
    bytes32 constant DEED = keccak256("local fixture");
    address public constant provider = address(0x1234);
    Authority public authority;
    address impl;
    TBA a;
    TBA b;

    function deploy(string memory artifact, bytes memory args) internal returns (address deployed) {
        bytes memory code = abi.encodePacked(vm.getCode(artifact), args);
        assembly { deployed := create(0, add(code, 32), mload(code)) }
        require(deployed.code.length > 0);
    }

    function account(uint256 id) internal returns (TBA result) {
        vm.mockCallRevert(
            N,
            abi.encodeWithSignature("ownerOf(uint256)", id),
            abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token")
        );
        // Canonical ERC-6551 runtime including the ERC-1167 proxy and four footer words.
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
        require(proxy.code.length == 173);
        vm.prank(B);
        authority.setAuthority(id);
        return TBA(payable(proxy));
    }

    function setUp() public {
        vm.chainId(1);
        vm.etch(V, hex"00");
        vm.etch(N, hex"00");
        impl = deploy("EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount", "");
        authority = Authority(deploy("EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", abi.encode(impl, V)));
        vm.mockCall(authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(0));
        vm.prank(B);
        authority.setImplementationApproval(impl, true);
        vm.prank(B);
        authority.setRecorder(address(this));
        a = account(761);
        b = account(871);
        uint256[] memory ids = new uint256[](2);
        ids[0] = 761;
        ids[1] = 871;
        vm.mockCall(
            V,
            abi.encodeWithSignature("getLock(uint256)", 7),
            abi.encode(ids, 630 ether, 0, 0, block.timestamp + 731 days, true, "mock")
        );
        vm.mockCall(authority.ORACLE(), abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
    }

    function configure(TBA wallet, uint256 key) internal {
        address who = vm.addr(key);
        vm.prank(B);
        wallet.configureDeedRole(address(authority), who);
    }

    function roles() internal {
        configure(a, 761);
        configure(b, 871);
    }

    function sigFor(uint256 key, bytes32 digest) internal returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(DEED, r, s, v);
    }

    function approve(uint256 id) internal {
        authority.approveDeedForBoundAccount(DEED, id, sigFor(id, authority.deedApprovalDigest(DEED, id)));
    }

    function testActualImplementationBothApprovals() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        require(authority.enforced(block.timestamp));
        require(a.state() == 1 && b.state() == 1);
        vm.prank(B);
        a.revokeDeedRole();
        require(!authority.enforced(block.timestamp));
    }

    function testRejectOtherRightKey() public {
        roles();
        bytes memory sig = sigFor(761, authority.deedApprovalDigest(DEED, 871));
        vm.expectRevert(abi.encodeWithSelector(Authority.InvalidBoundSignature.selector, 871));
        authority.approveDeedForBoundAccount(DEED, 871, sig);
    }

    function testRejectSameSigner() public {
        configure(a, 761);
        address who = vm.addr(761);
        vm.expectRevert(TBA.InvalidDeedRole.selector);
        vm.prank(B);
        b.configureDeedRole(address(authority), who);
    }

    function testRejectBalletSigner() public {
        vm.expectRevert(TBA.InvalidDeedRole.selector);
        vm.prank(B);
        a.configureDeedRole(address(authority), B);
    }

    function testRejectUnauthorizedSetup() public {
        vm.expectRevert(TBA.NotOwner.selector);
        a.configureDeedRole(address(authority), address(55));
    }

    function testNoExecution() public {
        roles();
        address who = vm.addr(761);
        vm.prank(who);
        (bool ok,) =
            address(a).call(abi.encodeWithSignature("execute(address,uint256,bytes,uint8)", B, 0, bytes(""), 0));
        require(!ok);
    }

    function testNoGenericValidation() public {
        roles();
        address who = vm.addr(761);
        require(a.isValidSigner(who, bytes("")) == bytes4(0));
        vm.prank(address(authority));
        require(a.isValidSigner(who, abi.encode(DEED)) == bytes4(0x523e3260));
        vm.prank(address(authority));
        require(a.isValidSignature(bytes32(0), new bytes(65)) == bytes4(0));
    }

    function testRejectOtherDigest() public {
        roles();
        bytes32 d = keccak256("unrelated");
        require(!authority.verifySigner(761, d, sigFor(761, d)));
    }

    function testRejectOtherCaller() public {
        roles();
        bytes32 d = authority.deedApprovalDigest(DEED, 761);
        require(a.isValidSignature(d, sigFor(761, d)) == bytes4(0));
    }

    function testMintEndsDeedValidation() public {
        roles();
        approve(761);
        vm.mockCall(N, abi.encodeWithSignature("ownerOf(uint256)", 761), abi.encode(B));
        require(!authority.boundAccountApproved(DEED, 761));
    }

    function testUnknownOwnerFailure() public {
        roles();
        approve(761);
        vm.mockCallRevert(N, abi.encodeWithSignature("ownerOf(uint256)", 761), hex"11223344");
        require(!authority.boundAccountApproved(DEED, 761));
    }

    function testCrossDeedReplay() public {
        roles();
        bytes memory sig = sigFor(761, authority.deedApprovalDigest(DEED, 761));
        vm.expectRevert(abi.encodeWithSelector(Authority.InvalidBoundSignature.selector, 761));
        authority.approveDeedForBoundAccount(keccak256("other"), 761, sig);
    }
}
