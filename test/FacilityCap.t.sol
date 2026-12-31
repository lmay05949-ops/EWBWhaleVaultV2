// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedRightsVault as Vault} from "../contracts/EWBUnmintedRightsVault.sol";
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";
import {EWBAaveDrawdownBridge as Bridge} from "../contracts/EWBAaveDrawdownBridge.sol";
import {VmPair} from "./DualApproval.t.sol";

contract CapRecorder {
    address public provider;
    address public authority;

    constructor(address authority_, address provider_) {
        authority = authority_;
        provider = provider_;
    }
}

contract CapToken {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function burn(address from, uint256 amt) external {
        balanceOf[from] -= amt;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }

    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt;
        balanceOf[to] += amt;
        return true;
    }

    function withdraw(uint256 amt) external {
        balanceOf[msg.sender] -= amt;
        payable(msg.sender).transfer(amt);
    }
}

contract CapDebt {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public borrowAllowance;

    function setAllowance(address from, address to, uint256 amt) external {
        borrowAllowance[from][to] = amt;
    }

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function burn(address from, uint256 amt) external {
        balanceOf[from] -= amt;
    }
}

contract CapPool {
    address constant W = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant D = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;

    function getUserAccountData(address) external pure returns (uint256, uint256, uint256, uint256, uint256, uint256) {
        return (400e8, 0, 300e8, 8400, 8000, type(uint256).max);
    }

    function borrow(address asset, uint256 amt, uint256 mode, uint16 referral, address provider) external {
        require(asset == W && mode == 2 && referral == 0);
        CapToken(W).mint(msg.sender, amt);
        CapDebt(D).mint(provider, amt);
    }

    function repay(address asset, uint256 amt, uint256 mode, address provider) external returns (uint256) {
        require(asset == W && mode == 2);
        CapToken(W).burn(msg.sender, amt);
        CapDebt(D).burn(provider, amt);
        return amt;
    }
}

/// @notice The shared facility cap starts at 20 WETH on both the authority and
///         the bridge and can be raised by Ballet before any draw is recorded,
///         never above the deed's 630 ETH face value. Raising it lets a
///         deed-backed facility draw more than 20 WETH while every draw keeps
///         the in-contract health factor floor of 2.0.
contract FacilityCapTest {
    VmPair constant vm = VmPair(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant B = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant N = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant O = address(0x2222);
    address constant R = 0x000000006551c19487814612e58FE06813775758;
    address constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    address constant P = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant W = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant D = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    address constant PROVIDER = address(0x1111);
    bytes32 constant DEED = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    string constant PURPOSE =
        "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days";
    Vault vault;
    Authority authority;
    Bridge bridge;
    CapRecorder recorder;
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

    function ids() internal pure returns (uint256[] memory out) {
        out = new uint256[](2);
        out[0] = 761;
        out[1] = 871;
    }

    function setUp() public {
        vm.chainId(1);
        vm.etch(N, hex"00");
        vm.etch(O, hex"00");
        vm.mockCall(O, abi.encodeWithSignature("getETHUSDPrice()"), abi.encode(1500 ether));
        vm.mockCall(O, abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        vm.mockCall(ORACLE, abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
        impl = deploy("EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount", "");
        vault = Vault(deploy("EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault", abi.encode(O)));
        authority = Authority(
            deploy("EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", abi.encode(impl, address(vault)))
        );
        vm.etch(W, type(CapToken).runtimeCode);
        vm.etch(D, type(CapDebt).runtimeCode);
        vm.etch(P, type(CapPool).runtimeCode);
        bridge = new Bridge(PROVIDER, impl, address(authority));
        recorder = new CapRecorder(address(authority), address(0x2222));
    }

    /// @notice Steps 4-15 of the production deed-only manifest.
    function bindDeed() internal {
        TBA a = makeAccount(761);
        TBA b = makeAccount(871);
        vm.prank(B);
        authority.setImplementationApproval(impl, true);
        vm.prank(B);
        authority.setAuthority(761);
        vm.prank(B);
        authority.setAuthority(871);
        vm.prank(B);
        a.configureDeedRole(address(authority), B);
        vm.prank(B);
        b.configureDeedRole(address(authority), B);
        vm.prank(B);
        vault.setDeedAuthority(address(authority));
        vm.prank(B);
        uint256 lockId = vault.lockDeedRights(ids(), PURPOSE, block.timestamp + 730 days);
        vm.prank(B);
        authority.approveDeedByController(DEED, 761);
        vm.prank(B);
        authority.approveDeedByController(DEED, 871);
        vm.prank(B);
        authority.bindLock(lockId, DEED);
    }

    function testDefaultCapsAreTwentyWeth() public {
        require(authority.FACILITY_CAP_WETH() == 20 ether, "authority default");
        require(authority.facilityCapWeth() == 20 ether, "authority cap");
        require(bridge.LIFETIME_CAP_WETH() == 20 ether, "bridge default");
        require(bridge.lifetimeCapWeth() == 20 ether, "bridge lifetime cap");
        require(bridge.drawLimit() == 20 ether, "bridge draw limit");
    }

    function testSetFacilityCapOnlyOwnerAndBounded() public {
        bindDeed();
        vm.expectRevert(Authority.NotOwner.selector);
        authority.setFacilityCap(315 ether);
        vm.prank(B);
        vm.expectRevert(Authority.ZeroAmount.selector);
        authority.setFacilityCap(0);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Authority.CapAboveCeiling.selector, 630 ether + 1, 630 ether));
        authority.setFacilityCap(630 ether + 1);
        vm.prank(B);
        authority.setFacilityCap(630 ether);
        require(authority.facilityCapWeth() == 630 ether, "cap at the deed face");
        require(authority.deedStatus(761).facilityCap == 630 ether, "deed status cap");
    }

    function testRaisedFacilityCapAllowsDrawsAboveTwentyWeth() public {
        bindDeed();
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(0)
        );
        vm.prank(B);
        authority.setRecorder(address(recorder));
        // With the default 20 WETH cap a 21 WETH recorded draw is refused.
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(21 ether)
        );
        vm.prank(address(recorder));
        vm.expectRevert(abi.encodeWithSelector(Authority.FacilityExceeded.selector, 21 ether, 20 ether));
        authority.recordDraw(21 ether, 0);
        // Raising the cap before any draw admits the same draw.
        vm.prank(B);
        authority.setFacilityCap(315 ether);
        vm.prank(address(recorder));
        authority.recordDraw(21 ether, 0);
        require(authority.drawnWeth() == 21 ether, "draw above 20 WETH recorded");
    }

    function testFacilityCapFrozenAfterFirstDraw() public {
        bindDeed();
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(0)
        );
        vm.prank(B);
        authority.setRecorder(address(recorder));
        vm.mockCall(
            authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", address(0x2222)), abi.encode(1 ether)
        );
        vm.prank(address(recorder));
        authority.recordDraw(1 ether, 0);
        vm.prank(B);
        vm.expectRevert(Authority.InvalidState.selector);
        authority.setFacilityCap(315 ether);
        require(authority.facilityCapWeth() == 20 ether, "cap unchanged");
    }

    function testSetLifetimeCapOnlyOwnerAndBounded() public {
        vm.expectRevert(Bridge.NotOwner.selector);
        bridge.setLifetimeCap(315 ether);
        vm.prank(B);
        vm.expectRevert(Bridge.ZeroAmount.selector);
        bridge.setLifetimeCap(0);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.LimitAboveCeiling.selector, 630 ether + 1, 630 ether));
        bridge.setLifetimeCap(630 ether + 1);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.LimitAboveCeiling.selector, 21 ether, 20 ether));
        bridge.setDrawLimit(21 ether);
        vm.prank(B);
        bridge.setLifetimeCap(315 ether);
        require(bridge.lifetimeCapWeth() == 315 ether && bridge.drawLimit() == 20 ether, "cap raised");
        vm.prank(B);
        bridge.setDrawLimit(315 ether);
        require(bridge.drawLimit() == 315 ether, "limit raised");
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.LimitAboveCeiling.selector, 316 ether, 315 ether));
        bridge.setDrawLimit(316 ether);
        // A lower lifetime cap also lowers the draw limit beneath it.
        vm.prank(B);
        bridge.setLifetimeCap(50 ether);
        require(bridge.lifetimeCapWeth() == 50 ether && bridge.drawLimit() == 50 ether, "limit clamped");
    }

    function testRaisedBridgeCapsAllowDrawAboveTwentyWeth() public {
        bindDeed();
        vm.prank(B);
        authority.setRecorder(address(bridge));
        CapDebt(D).setAllowance(PROVIDER, address(bridge), 400 ether);
        // Bridge cap alone is not enough: the authority still refuses above 20.
        vm.prank(B);
        bridge.setLifetimeCap(315 ether);
        vm.prank(B);
        bridge.setDrawLimit(315 ether);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Authority.FacilityExceeded.selector, 25 ether, 20 ether));
        bridge.drawWETH(25 ether);
        require(bridge.drawnWeth() == 0 && authority.drawnWeth() == 0, "atomic rollback");
        // Both caps raised: the 25 WETH draw settles to Ballet and is recorded.
        vm.prank(B);
        authority.setFacilityCap(315 ether);
        vm.prank(B);
        bridge.drawWETH(25 ether);
        require(bridge.drawnWeth() == 25 ether && authority.drawnWeth() == 25 ether, "draw recorded");
        require(CapToken(W).balanceOf(B) == 25 ether, "settled to Ballet");
        require(CapToken(W).balanceOf(address(bridge)) == 0, "nothing left in bridge");
    }

    /// @notice Exercise the distinct 50 WETH configuration against mocked
    ///         Aave and WETH, without changing the existing 20 WETH defaults.
    function testFiftyWethFacilityEnforcesCapSettlementAndRelease() public {
        bindDeed();
        vm.prank(B);
        authority.setRecorder(address(bridge));
        vm.prank(B);
        authority.setFacilityCap(50 ether);
        vm.prank(B);
        bridge.setLifetimeCap(50 ether);
        vm.prank(B);
        bridge.setDrawLimit(50 ether);

        require(authority.facilityCapWeth() == 50 ether, "authority cap");
        require(bridge.lifetimeCapWeth() == 50 ether, "bridge lifetime cap");
        require(bridge.drawLimit() == 50 ether, "bridge draw limit");

        // Deliberately grant adequate mock delegation above the cap to prove
        // the adapter itself rejects an excessive draw.
        CapDebt(D).setAllowance(PROVIDER, address(bridge), 51 ether);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.DrawLimitExceeded.selector, 50 ether + 1, 50 ether));
        bridge.drawWETH(50 ether + 1);
        require(bridge.drawnWeth() == 0 && authority.drawnWeth() == 0, "rejected draw is atomic");
        require(CapDebt(D).balanceOf(PROVIDER) == 0, "no debt on rejection");
        require(CapToken(W).balanceOf(B) == 0, "no payout on rejection");

        vm.prank(B);
        bridge.drawWETH(50 ether);
        require(bridge.drawnWeth() == 50 ether && authority.drawnWeth() == 50 ether, "shared draw recorded");
        require(CapDebt(D).balanceOf(PROVIDER) == 50 ether, "provider debt");
        require(CapToken(W).balanceOf(B) == 50 ether, "Ballet settlement");
        require(CapToken(W).balanceOf(address(bridge)) == 0, "no bridge residue");

        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.DrawLimitExceeded.selector, 50 ether + 1, 50 ether));
        bridge.drawWETH(1);
        vm.prank(B);
        vm.expectRevert(Authority.InvalidState.selector);
        authority.setFacilityCap(51 ether);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.DrawAlreadyRecorded.selector, 50 ether));
        bridge.setLifetimeCap(51 ether);

        // Maturity alone is not a release: the debt is still outstanding.
        vm.warp(block.timestamp + 730 days);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Authority.DebtOutstanding.selector, 50 ether));
        authority.release();

        vm.prank(B);
        require(CapToken(W).transfer(address(bridge), 50 ether), "repayment transfer");
        vm.prank(B);
        bridge.repayWETH(50 ether);
        require(CapDebt(D).balanceOf(PROVIDER) == 0, "mock debt repaid");
        vm.prank(B);
        authority.release();
        require(!authority.locked(), "authority released after maturity and repayment");

        vm.prank(B);
        vault.unlockDeedRights(authority.whaleLockId());
        require(!vault.isMintingRightLocked(761) && !vault.isMintingRightLocked(871), "rights unlocked");
    }

    function testLifetimeCapFrozenAfterDraw() public {
        bindDeed();
        vm.prank(B);
        authority.setRecorder(address(bridge));
        CapDebt(D).setAllowance(PROVIDER, address(bridge), 400 ether);
        vm.prank(B);
        bridge.drawWETH(1 ether);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Bridge.DrawAlreadyRecorded.selector, 1 ether));
        bridge.setLifetimeCap(315 ether);
        require(bridge.lifetimeCapWeth() == 20 ether, "cap unchanged");
        // The draw limit stays adjustable under the fixed lifetime cap.
        vm.prank(B);
        bridge.setDrawLimit(10 ether);
        require(bridge.drawLimit() == 10 ether, "limit adjustable");
    }
}
