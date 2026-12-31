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
    mapping(uint256 => uint256) public outstandingByLock;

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
        // Ballet owns the vault, so Ballet is the minting-rights controller.
        vm.mockCall(V, abi.encodeWithSignature("owner()"), abi.encode(B));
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
        vm.mockCall(V, abi.encodeWithSignature("oracle()"), abi.encode(authority.ORACLE()));
    }

    function configure(TBA wallet) internal {
        vm.prank(B);
        wallet.configureDeedRole(address(authority), B);
    }

    function roles() internal {
        configure(a);
        configure(b);
    }

    function approve(uint256 id) internal {
        vm.prank(B);
        authority.approveDeedByController(DEED, id);
    }

    function testActualImplementationBothApprovals() public {
        roles();
        require(a.deedSigner() == B && b.deedSigner() == B);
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

    function testBalletIsSoleController() public {
        require(authority.controller() == B && authority.owner() == B);
        require(authority.balletControlsMintingRights());
    }

    function testRejectNonBalletValidationKey() public {
        vm.expectRevert(TBA.InvalidDeedRole.selector);
        vm.prank(B);
        a.configureDeedRole(address(authority), address(55));
    }

    function testBothAccountsShareBalletKey() public {
        configure(a);
        configure(b);
        require(a.deedSigner() == B && b.deedSigner() == B);
        require(a.deedAuthority() == b.deedAuthority());
    }

    function testBindLockNeedsBalletOwnedVault() public {
        roles();
        approve(761);
        approve(871);
        vm.mockCall(V, abi.encodeWithSignature("owner()"), abi.encode(address(0xBEEF)));
        require(!authority.balletControlsMintingRights());
        vm.expectRevert(Authority.NotBalletController.selector);
        vm.prank(B);
        authority.bindLock(7, DEED);
    }

    function testOnlyBalletCanApproveDeed() public {
        roles();
        vm.expectRevert(Authority.NotOwner.selector);
        authority.approveDeedByController(DEED, 761);
    }

    function testApprovalIsPerRightAndPerDeed() public {
        roles();
        approve(761);
        require(authority.boundAccountApproved(DEED, 761));
        require(!authority.boundAccountApproved(DEED, 871));
        approve(871);
        require(!authority.boundAccountApproved(keccak256("other"), 761));
    }

    function testDuplicateApprovalRefused() public {
        roles();
        approve(761);
        vm.expectRevert(Authority.InvalidState.selector);
        vm.prank(B);
        authority.approveDeedByController(DEED, 761);
    }

    function testDuplicatePledgeRefused() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        vm.expectRevert(Authority.InvalidState.selector);
        vm.prank(B);
        authority.bindLock(8, keccak256("second pledge"));
    }

    function testFaceAndTermConstants() public {
        require(authority.PROPOSED_VALUE_ETH() == 315 ether);
        require(authority.DEED_VALUE_ETH() == 630 ether);
        require(authority.TERM() == 730 days);
        require(authority.FACILITY_CAP_WETH() == 20 ether);
        require(authority.MIN_HEALTH_FACTOR() == 2e18);
    }

    function testReleaseRequiresExpiryAndFullRepayment() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        // Before maturity with zero debt, release reverts NotMatured.
        vm.expectRevert(abi.encodeWithSelector(Authority.NotMatured.selector, block.timestamp + 731 days));
        vm.prank(B);
        authority.release();
        // At maturity, any outstanding debt blocks release.
        vm.warp(block.timestamp + 731 days);
        vm.mockCall(authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(1 ether));
        vm.expectRevert(abi.encodeWithSelector(Authority.DebtOutstanding.selector, 1 ether));
        vm.prank(B);
        authority.release();
        vm.mockCall(authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(0));
        vm.prank(B);
        authority.release();
        require(!authority.locked());
    }

    function testReleaseBlockedByUsdcPrincipal() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        vm.warp(block.timestamp + 731 days);
        outstandingByLock[7] = 5_000e6;
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcOutstanding.selector, 5_000e6));
        vm.prank(B);
        authority.release();
        outstandingByLock[7] = 0;
        vm.prank(B);
        authority.release();
        require(!authority.locked());
    }

    /// @notice Deed-only state (no recorder ever wired) releases at maturity
    ///         with zero debt; the full sequence is exercised in
    ///         DeedOnlyRelease.t.sol. Here the recorder is explicitly cleared
    ///         in a fresh authority to prove release no longer reverts.
    function testReleaseWithoutRecorderSucceedsWhenNoDrawRecorded() public {
        Authority bare =
            Authority(deploy("EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", abi.encode(impl, V)));
        vm.prank(B);
        bare.setImplementationApproval(impl, true);
        require(bare.recorder() == address(0));
        vm.mockCall(
            V,
            abi.encodeWithSignature("getLock(uint256)", 7),
            abi.encode(ids761_871(), 630 ether, 0, 0, block.timestamp + 731 days, true, "mock")
        );
        vm.mockCall(bare.ORACLE(), abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        vm.mockCall(V, abi.encodeWithSignature("oracle()"), abi.encode(bare.ORACLE()));
        // Bind requires both bound accounts on the bare authority; mock them as deployed.
        _bindBare(bare);
        vm.warp(block.timestamp + 731 days);
        vm.prank(B);
        bare.release();
        require(!bare.locked());
    }

    function ids761_871() internal pure returns (uint256[] memory ids) {
        ids = new uint256[](2);
        ids[0] = 761;
        ids[1] = 871;
    }

    function _bindBare(Authority bare) internal {
        address[2] memory deployed;
        for (uint256 i = 0; i < 2; i++) {
            uint256 id = i == 0 ? 761 : 871;
            unminted(id);
            address proxy = address(uint160(0x20000 + id));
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
            bare.setAuthority(id);
            deployed[i] = proxy;
        }
        for (uint256 i = 0; i < 2; i++) {
            uint256 id = i == 0 ? 761 : 871;
            vm.prank(B);
            TBA(payable(deployed[i])).configureDeedRole(address(bare), B);
            vm.prank(B);
            bare.approveDeedByController(DEED, id);
        }
        vm.prank(B);
        bare.bindLock(7, DEED);
        require(bare.locked() && bare.recorder() == address(0));
    }

    function testReleaseFailsClosedOnRevertingRecorder() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        vm.warp(block.timestamp + 731 days);
        // A reverting recorder call blocks release rather than reading as zero.
        vm.mockCallRevert(address(this), abi.encodeWithSignature("outstandingByLock(uint256)", uint256(7)), bytes(""));
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcDebtUnreadable.selector, 7));
        vm.prank(B);
        authority.release();
        require(authority.locked());
    }

    function testReleaseFailsClosedOnShortAnswer() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        vm.warp(block.timestamp + 731 days);
        // Fewer than 32 returned bytes is not a valid debt balance.
        vm.mockCall(address(this), abi.encodeWithSignature("outstandingByLock(uint256)", uint256(7)), hex"1234");
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcDebtUnreadable.selector, 7));
        vm.prank(B);
        authority.release();
        require(authority.locked());
    }

    function testEnforcedForBindsExactLockAndRights() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        require(authority.enforcedFor(7, block.timestamp));
        require(!authority.enforcedFor(8, block.timestamp));
        require(!authority.enforcedFor(0, block.timestamp));
        // A different right set on the bound lock ends both enforced() and enforcedFor().
        uint256[] memory ids = new uint256[](2);
        ids[0] = 761;
        ids[1] = 636;
        vm.mockCall(
            V,
            abi.encodeWithSignature("getLock(uint256)", 7),
            abi.encode(ids, 630 ether, 0, 0, block.timestamp + 731 days, true, "mock")
        );
        require(!authority.enforced(block.timestamp));
        require(!authority.enforcedFor(7, block.timestamp));
    }

    function testRecordDrawCapIsTwentyWeth() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(19 ether)
        );
        authority.recordDraw(19 ether, 0);
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(21 ether)
        );
        vm.expectRevert(abi.encodeWithSelector(Authority.FacilityExceeded.selector, 21 ether, 20 ether));
        authority.recordDraw(2 ether, 19 ether);
    }

    function testReserveLiquidityUsesUnderlyingHeldByAToken() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        // Aave position: $50,000 collateral, 8,400 bps threshold, no debt, room enough for > 20 WETH.
        vm.mockCall(
            authority.POOL(),
            abi.encodeWithSignature("getUserAccountData(address)", provider),
            abi.encode(
                uint256(50_000e8), uint256(0), uint256(50_000e8), uint256(8400), uint256(8100), type(uint256).max
            )
        );
        vm.mockCall(
            authority.AAVE_ORACLE(),
            abi.encodeWithSignature("getAssetPrice(address)", authority.WETH()),
            abi.encode(uint256(1500e8))
        );
        vm.mockCall(
            authority.WETH_DEBT(),
            abi.encodeWithSignature("borrowAllowance(address,address)", provider, address(this)),
            abi.encode(20 ether)
        );
        // Liquidity is the WETH held by the aToken contract, not aWETH's own balance.
        vm.mockCall(
            authority.WETH(),
            abi.encodeWithSignature("balanceOf(address)", authority.A_WETH()),
            abi.encode(uint256(3 ether))
        );
        Authority.PositionView memory p = authority.positionStatus();
        require(p.positionReadable);
        require(p.calculatedCapacityWeth == 3 ether, "liquidity cap");
        require(p.wethDelegation == 20 ether);
        // Financial HOLD: authorised drawdown stays 0 until certified.
        require(p.authorizedDrawdownWeth == 0);
        require(p.authorizedDrawdownWeth <= authority.FACILITY_CAP_WETH());
    }

    function testPositionStressCollateralInterestAndDelegation() public {
        roles();
        approve(761);
        approve(871);
        vm.prank(B);
        authority.bindLock(7, DEED);
        vm.mockCall(
            authority.AAVE_ORACLE(),
            abi.encodeWithSignature("getAssetPrice(address)", authority.WETH()),
            abi.encode(uint256(1500e8))
        );
        vm.mockCall(
            authority.WETH(),
            abi.encodeWithSignature("balanceOf(address)", authority.A_WETH()),
            abi.encode(uint256(100 ether))
        );
        vm.mockCall(
            authority.WETH_DEBT(),
            abi.encodeWithSignature("borrowAllowance(address,address)", provider, address(this)),
            abi.encode(20 ether)
        );

        // Base position: $100,000 collateral, 84% threshold, no debt, capacity 28 WETH.
        _mockPool(100_000e8, 0, 100_000e8, type(uint256).max);
        Authority.PositionView memory p = authority.positionStatus();
        require(p.calculatedCapacityWeth == 28 ether, "base capacity");
        require(p.wethDelegation == 20 ether, "delegation read");
        require(p.authorizedDrawdownWeth == 0, "hold keeps drawdown zero");

        // Collateral deteriorates 25% and 60%: capacity falls to 21 and 11.2 WETH.
        _mockPool(75_000e8, 0, 100_000e8, 1.5e18);
        p = authority.positionStatus();
        require(p.calculatedCapacityWeth == 21 ether, "25% drop capacity");
        _mockPool(40_000e8, 0, 100_000e8, 1.02e18);
        p = authority.positionStatus();
        require(p.calculatedCapacityWeth == 11.2 ether, "60% drop capacity");

        // Interest accumulates: $20,000 debt shrinks the health-factor room to 22,000 base.
        _mockPool(100_000e8, 20_000e8, 100_000e8, 1.43e18);
        p = authority.positionStatus();
        require(p.calculatedCapacityWeth == (uint256(22_000e8) * 1e18) / 1500e8, "interest capacity");

        // Debt above the 2.0x health ceiling leaves no room to borrow.
        _mockPool(100_000e8, 45_000e8, 100_000e8, 0.95e18);
        p = authority.positionStatus();
        require(p.calculatedCapacityWeth == 0, "over-indebted capacity");
        require(p.authorizedDrawdownWeth == 0, "over-indebted drawdown");

        // Delegation withdrawn: the delegation read is zero.
        _mockPool(100_000e8, 0, 100_000e8, type(uint256).max);
        vm.mockCall(
            authority.WETH_DEBT(),
            abi.encodeWithSignature("borrowAllowance(address,address)", provider, address(this)),
            abi.encode(0)
        );
        p = authority.positionStatus();
        require(p.wethDelegation == 0, "delegation withdrawn");
        require(p.authorizedDrawdownWeth == 0, "no delegation drawdown");

        // Interest recorded as outstanding WETH debt is reported, and the
        // facility cap still bounds any drawdown while HOLD keeps it at zero.
        vm.mockCall(authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(5 ether));
        p = authority.positionStatus();
        require(p.outstandingDebtWeth == 5 ether, "outstanding debt");
        require(p.authorizedDrawdownWeth <= authority.FACILITY_CAP_WETH(), "facility bound");
    }

    function _mockPool(uint256 collateral, uint256 debt, uint256 available, uint256 hf) private {
        vm.mockCall(
            authority.POOL(),
            abi.encodeWithSignature("getUserAccountData(address)", provider),
            abi.encode(collateral, debt, available, uint256(8400), uint256(8100), hf)
        );
    }

    function testNoExecution() public {
        roles();
        (bool ok,) =
            address(a).call(abi.encodeWithSignature("execute(address,uint256,bytes,uint8)", B, 0, bytes(""), 0));
        require(!ok);
    }

    function testNoGenericValidation() public {
        roles();
        require(a.isValidSigner(B, bytes("")) == bytes4(0));
        vm.prank(address(authority));
        require(a.isValidSigner(B, abi.encode(DEED)) == bytes4(0x523e3260));
        vm.prank(address(authority));
        require(a.isValidSignature(bytes32(0), new bytes(65)) == bytes4(0));
    }

    function testRejectOtherCaller() public {
        roles();
        bytes32 d = authority.deedApprovalDigest(DEED, 761);
        require(a.isValidSignature(d, new bytes(97)) == bytes4(0));
    }

    function testRevokeEndsBalletApproval() public {
        roles();
        approve(761);
        require(authority.boundAccountApproved(DEED, 761));
        vm.prank(B);
        a.revokeDeedRole();
        require(!authority.boundAccountApproved(DEED, 761));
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
}
