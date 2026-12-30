// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBTwoRightWETHHandshake as Deal} from "../contracts/EWBTwoRightWETHHandshake.sol";

interface VmPair {
    function chainId(uint256) external;
    function prank(address) external;
    function expectRevert(bytes4) external;
    function etch(address, bytes calldata) external;
    function mockCall(address, bytes calldata, bytes calldata) external;
    function mockCallRevert(address, bytes calldata, bytes calldata) external;
}

contract PairToken {
    mapping(address => uint256) public balanceOf;

    function mint(address user, uint256 amt) external {
        balanceOf[user] += amt;
    }

    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt;
        balanceOf[to] += amt;
        return true;
    }
}

contract PairPool {
    address constant W = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant D = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    uint256 public afterHF;
    bool public borrowed;

    function setHF(uint256 hf) external {
        afterHF = hf;
    }

    function getUserAccountData(address) external view returns (uint256, uint256, uint256, uint256, uint256, uint256) {
        return (100e8, 0, 75e8, 8000, 7500, borrowed ? afterHF : type(uint256).max);
    }

    function borrow(address asset, uint256 amt, uint256 mode, uint16 referral, address provider) external {
        require(asset == W && mode == 2 && referral == 0 && amt == 20 ether && provider == address(123));
        borrowed = true;
        PairToken(W).mint(msg.sender, amt);
        PairToken(D).mint(provider, amt);
    }
}

contract PairDebt is PairToken {
    function borrowAllowance(address user, address) external view returns (uint256) {
        return 20 ether - balanceOf[user];
    }
}

contract PairWETHTest {
    VmPair constant vm = VmPair(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant V = 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;
    address constant B = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant N = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant P = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant W = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant D = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    address constant O = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    address constant L = address(123);
    Deal deal;

    function mock(address a, string memory sig, bytes memory data) internal {
        vm.mockCall(a, abi.encodeWithSignature(sig), data);
    }

    function right(uint256 id, uint256 tier, uint256 lock) internal {
        vm.mockCallRevert(
            N,
            abi.encodeWithSignature("ownerOf(uint256)", id),
            abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token")
        );
        vm.mockCall(V, abi.encodeWithSignature("tokenTiers(uint256)", id), abi.encode(tier, true));
        vm.mockCall(V, abi.encodeWithSignature("isMintingRightLocked(uint256)", id), abi.encode(lock != 0));
        vm.mockCall(V, abi.encodeWithSignature("tokenIdToLockId(uint256)", id), abi.encode(lock));
    }

    function vault(uint256 a, uint256 b, uint256 face, bool active, uint256 expiry) internal {
        uint256[] memory ids = new uint256[](2);
        ids[0] = a;
        ids[1] = b;
        vm.mockCall(
            V, abi.encodeWithSignature("getLock(uint256)", 7), abi.encode(ids, face, 0, 0, expiry, active, "test")
        );
    }

    function setUp() public {
        vm.chainId(1);
        vm.etch(V, hex"00");
        vm.etch(N, hex"00");
        vm.etch(O, hex"00");
        vm.etch(P, type(PairPool).runtimeCode);
        vm.etch(W, type(PairToken).runtimeCode);
        vm.etch(D, type(PairDebt).runtimeCode);
        PairPool(P).setHF(2e18);
        mock(V, "owner()", abi.encode(B));
        mock(V, "paused()", abi.encode(false));
        mock(O, "getFloorPriceETH()", abi.encode(4 ether));
        mock(O, "getETHUSDPrice()", abi.encode(1500 ether));
        mock(P, "ADDRESSES_PROVIDER()", abi.encode(O));
        mock(O, "getPriceOracle()", abi.encode(O));
        vm.mockCall(O, abi.encodeWithSignature("getAssetPrice(address)", W), abi.encode(1e8));
        mock(D, "POOL()", abi.encode(P));
        mock(D, "UNDERLYING_ASSET_ADDRESS()", abi.encode(W));
        right(761, 0, 7);
        right(871, 0, 7);
        vault(761, 871, 630 ether, true, block.timestamp + 731 days);
        deal = new Deal(L, V.codehash, N.codehash);
    }

    function bind(uint256 id) internal {
        bytes32 d = keccak256("fixture");
        vm.prank(B);
        deal.bindDeed(Deal.Agreement(d, d, d, id, block.timestamp + 730 days, block.timestamp + 1 days));
    }

    function accept() internal {
        bytes32 c = deal.commitment();
        vm.prank(L);
        deal.acceptCredit(c);
    }

    function draw() internal {
        vm.prank(B);
        deal.borrowAndForward(20 ether);
    }

    function invalid() internal {
        vm.expectRevert(Deal.InvalidSecurity.selector);
        bind(7);
    }

    function revoke() internal {
        vm.mockCall(D, abi.encodeWithSignature("borrowAllowance(address,address)", L, address(deal)), abi.encode(0));
    }

    function testZeroLock() public {
        vm.expectRevert(Deal.InvalidSecurity.selector);
        bind(0);
    }

    function testStandard() public {
        right(871, 3, 7);
        invalid();
    }

    function testUnlocked() public {
        right(761, 0, 0);
        invalid();
    }

    function testSplit() public {
        right(871, 0, 8);
        invalid();
    }

    function testDifferentPair() public {
        vault(636, 640, 630 ether, true, type(uint256).max);
        invalid();
    }

    function testFace() public {
        vault(761, 871, 650 ether, true, type(uint256).max);
        invalid();
    }

    function testShortLock() public {
        vault(761, 871, 630 ether, true, block.timestamp + 729 days);
        invalid();
    }

    function testNoDelegation() public {
        bind(7);
        revoke();
        bytes32 c = deal.commitment();
        vm.expectRevert(Deal.MissingAllowance.selector);
        vm.prank(L);
        deal.acceptCredit(c);
    }

    function testNoCollateral() public {
        bind(7);
        bytes32 c = deal.commitment();
        vm.mockCall(
            P, abi.encodeWithSignature("getUserAccountData(address)", L), abi.encode(0, 0, 0, 0, 0, type(uint256).max)
        );
        vm.expectRevert(Deal.InsufficientCapacity.selector);
        vm.prank(L);
        deal.acceptCredit(c);
    }

    function testUnrelatedRevert() public {
        vm.mockCallRevert(N, abi.encodeWithSignature("ownerOf(uint256)", 871), hex"deadbeef");
        invalid();
    }

    function testNoConsent() public {
        bind(7);
        vm.expectRevert(Deal.InvalidState.selector);
        draw();
    }

    function testRevoked() public {
        bind(7);
        accept();
        revoke();
        vm.expectRevert(Deal.MissingAllowance.selector);
        draw();
    }

    function testReleased() public {
        bind(7);
        accept();
        vault(761, 871, 630 ether, false, type(uint256).max);
        vm.expectRevert(Deal.InvalidSecurity.selector);
        draw();
    }

    function testLowHealthRollsBack() public {
        bind(7);
        accept();
        PairPool(P).setHF(2e18 - 1);
        vm.expectRevert(Deal.InsufficientCapacity.selector);
        draw();
        require(!PairPool(P).borrowed() && !deal.drawn());
    }

    function testOneDraw() public {
        vault(871, 761, 630 ether, true, type(uint256).max);
        bind(7);
        accept();
        draw();
        require(
            PairToken(W).balanceOf(B) == 20 ether && PairToken(D).balanceOf(L) == 20 ether
                && deal.remainingFacility() == 0
        );
        vm.expectRevert(Deal.InvalidTranche.selector);
        draw();
    }
}
