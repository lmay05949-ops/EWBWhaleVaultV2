// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBDeedCreditHandshake as Deal} from "../contracts/EWBDeedCreditHandshake.sol";

import {EWBMintingRightsAuthority as Auth} from "../contracts/EWBMintingRightsAuthority.sol";
import {EWBAaveDrawdownBridge as Bridge} from "../contracts/EWBAaveDrawdownBridge.sol";

interface VmPair {
    function expectRevert(bytes calldata) external;
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
    function addr(uint256) external returns (address);
    function warp(uint256) external;
    function deal(address, uint256) external;
    function getCode(string calldata) external returns (bytes memory);
    function chainId(uint256) external;
    function prank(address) external;
    function expectRevert(bytes4) external;
    function etch(address, bytes calldata) external;
    function mockCall(address, bytes calldata, bytes calldata) external;
    function mockCallRevert(address, bytes calldata, bytes calldata) external;
}

contract AccountFixture {
    uint256 immutable id;
    address immutable key;

    constructor(uint256 id_, address key_) {
        id = id_;
        key = key_;
    }

    function token() external view returns (uint256, address, uint256) {
        return (1, 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4, id);
    }

    function isValidSignature(bytes32 digest, bytes calldata sig) external view returns (bytes4) {
        (uint8 v, bytes32 r, bytes32 s) = abi.decode(sig, (uint8, bytes32, bytes32));
        return ecrecover(digest, v, r, s) == key ? bytes4(0x1626ba7e) : bytes4(0);
    }
}

contract PairToken {
    function burn(address user, uint256 amt) external {
        balanceOf[user] -= amt;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }

    function withdraw(uint256 amt) external {
        balanceOf[msg.sender] -= amt;
        payable(msg.sender).transfer(amt);
    }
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

    bool public skipDebt;

    function ignoreDebt() external {
        skipDebt = true;
    }

    function repay(address asset, uint256 amt, uint256 mode, address provider) external returns (uint256) {
        require(
            asset == W && mode == 2
                && (provider == address(123) || provider == 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf)
        );
        PairToken(W).burn(msg.sender, amt);
        if (!skipDebt) PairToken(D).burn(provider, amt);
        return amt;
    }

    function borrow(address asset, uint256 amt, uint256 mode, uint16 referral, address provider) external {
        require(
            asset == W && mode == 2 && referral == 0 && amt == 20 ether
                && (provider == address(123) || provider == 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf)
        );
        borrowed = true;
        PairToken(W).mint(msg.sender, amt);
        if (!skipDebt) PairToken(D).mint(provider, amt);
    }
}

contract PairDebt is PairToken {
    function borrowAllowance(address user, address) external view returns (uint256) {
        return 20 ether - balanceOf[user];
    }
}

contract DualApprovalTest {
    Auth auth;
    Bridge bridge;
    address constant IMPL = address(0x8888);
    bytes32 constant DEED = keccak256("fixture");

    function deploy(string memory name, bytes memory args) internal returns (address a) {
        bytes memory code = abi.encodePacked(vm.getCode(name), args);
        assembly { a := create(0, add(code, 32), mload(code)) }
        require(a != address(0));
    }

    function account(uint256 id) internal {
        address ac = address(new AccountFixture(id, vm.addr(id)));
        vm.mockCall(
            auth.REGISTRY(),
            abi.encodeWithSignature("account(address,bytes32,uint256,address,uint256)", IMPL, bytes32(0), 1, N, id),
            abi.encode(ac)
        );
        vm.prank(B);
        auth.setAuthority(id);
    }

    function signature(uint256 id, bytes32 d) internal returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 ss) = vm.sign(id, auth.deedApprovalDigest(d, id));
        return abi.encode(v, r, ss);
    }

    function approve(uint256 id) internal {
        auth.approveDeedForBoundAccount(DEED, id, signature(id, DEED));
    }

    function configure(bool handshake) internal {
        vm.prank(B);
        auth.setImplementationApproval(IMPL, true);
        account(761);
        account(871);
        address rec = handshake ? address(deal) : address(bridge);
        // Release fails closed unless the recorder answers outstandingByLock.
        // The WETH handshake answers it itself (its outstanding WETH debt); the
        // bridge carries no USDC principal, so it answers zero.
        if (!handshake) {
            vm.mockCall(rec, abi.encodeWithSignature("outstandingByLock(uint256)", uint256(7)), abi.encode(uint256(0)));
        }
        vm.prank(B);
        auth.setRecorder(rec);
    }

    function bindVault() internal {
        vm.prank(B);
        auth.bindLock(7, DEED);
    }

    function activate(bool handshake) internal {
        configure(handshake);
        approve(761);
        approve(871);
        bindVault();
    }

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
        mock(V, "oracle()", abi.encode(O));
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
        vm.etch(IMPL, hex"00");
        auth = Auth(deploy("EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", abi.encode(IMPL, V)));
        deal = Deal(
            deploy(
                "EWBDeedCreditHandshake.sol:EWBDeedCreditHandshake",
                abi.encode(L, address(auth), V.codehash, N.codehash)
            )
        );
        bridge = Bridge(
            payable(deploy("EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge", abi.encode(L, IMPL, address(auth))))
        );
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

    function testUnapproved() public {
        vm.expectRevert(abi.encodeWithSelector(Auth.ImplementationNotApproved.selector, IMPL));
        bindVault();
    }

    function testCodeless() public {
        vm.etch(IMPL, hex"");
        vm.expectRevert(abi.encodeWithSelector(Auth.ImplementationNotApproved.selector, IMPL));
        vm.prank(B);
        auth.setImplementationApproval(IMPL, true);
    }

    function testCodeChanged() public {
        configure(false);
        approve(761);
        approve(871);
        vm.etch(IMPL, hex"6000");
        vm.expectRevert(abi.encodeWithSelector(Auth.ImplementationNotApproved.selector, IMPL));
        bindVault();
    }

    function testMissing871() public {
        configure(false);
        approve(761);
        vm.expectRevert(abi.encodeWithSelector(Auth.MissingBoundAccountApproval.selector, 871));
        bindVault();
    }

    function testMissing761() public {
        configure(false);
        approve(871);
        vm.expectRevert(abi.encodeWithSelector(Auth.MissingBoundAccountApproval.selector, 761));
        bindVault();
    }

    function testReplayDeed() public {
        configure(false);
        bytes memory sig = signature(761, DEED);
        vm.expectRevert(abi.encodeWithSelector(Auth.InvalidBoundSignature.selector, 761));
        auth.approveDeedForBoundAccount(keccak256("other"), 761, sig);
    }

    function testReplayAccount() public {
        configure(false);
        bytes memory sig = signature(761, DEED);
        vm.expectRevert(abi.encodeWithSelector(Auth.InvalidBoundSignature.selector, 871));
        auth.approveDeedForBoundAccount(DEED, 871, sig);
    }

    function testRevocationEpoch() public {
        configure(false);
        approve(761);
        bytes memory sig = signature(871, DEED);
        vm.prank(B);
        auth.setImplementationApproval(IMPL, false);
        vm.prank(B);
        auth.setImplementationApproval(IMPL, true);
        require(!auth.boundAccountApproved(DEED, 761));
        vm.expectRevert(abi.encodeWithSelector(Auth.InvalidBoundSignature.selector, 871));
        auth.approveDeedForBoundAccount(DEED, 871, sig);
    }

    function testNoManualLedger() public {
        activate(false);
        vm.expectRevert(Auth.Unauthorized.selector);
        vm.prank(B);
        auth.recordDraw(20 ether, 0);
        vm.expectRevert(Auth.Unauthorized.selector);
        vm.prank(B);
        auth.recordRepay(20 ether, 20 ether);
    }

    function check(uint256 expected) internal view {
        require(auth.debtWeth() == expected && PairDebt(D).balanceOf(L) == expected);
    }

    function testBridgeAndInterest() public {
        activate(false);
        vm.prank(B);
        bridge.drawWETH(20 ether);
        check(20 ether);
        require(auth.drawnWeth() == 20 ether && PairToken(W).balanceOf(B) == 20 ether);
        PairDebt(D).mint(L, 1 ether);
        check(21 ether);
        vm.prank(B);
        auth.setImplementationApproval(IMPL, false);
        require(!auth.enforced(block.timestamp));
        PairToken(W).mint(address(bridge), 21 ether);
        vm.prank(B);
        bridge.repayWETH(5 ether);
        check(16 ether);
        vm.warp(block.timestamp + 732 days);
        vm.expectRevert(abi.encodeWithSelector(Auth.DebtOutstanding.selector, 16 ether));
        vm.prank(B);
        auth.release();
        vm.prank(B);
        bridge.repayWETH(16 ether);
        check(0);
        vm.prank(B);
        auth.release();
    }

    function testEth() public {
        activate(false);
        vm.deal(W, 20 ether);
        uint256 beforeBal = B.balance;
        vm.prank(B);
        bridge.drawETH(20 ether);
        check(20 ether);
        require(B.balance == beforeBal + 20 ether && auth.drawnWeth() == 20 ether);
    }

    function testHandshake() public {
        activate(true);
        bind(7);
        accept();
        draw();
        check(20 ether);
        require(auth.drawnWeth() == 20 ether);
        PairToken(W).mint(address(deal), 20 ether);
        vm.prank(B);
        deal.repayWETH(20 ether);
        check(0);
    }

    function testDirectRepayment() public {
        activate(false);
        vm.prank(B);
        bridge.drawWETH(20 ether);
        PairToken(W).mint(address(this), 20 ether);
        PairPool(P).repay(W, 20 ether, 2, L);
        check(0);
        require(auth.drawnWeth() == 20 ether);
    }

    function testWrongRoute() public {
        activate(true);
        vm.expectRevert(Bridge.WrongRoute.selector);
        vm.prank(B);
        bridge.drawWETH(20 ether);
    }

    function testWrongDeed() public {
        activate(true);
        vm.expectRevert(Deal.InvalidSecurity.selector);
        vm.prank(B);
        deal.bindDeed(
            Deal.Agreement(keccak256("other"), DEED, DEED, 7, block.timestamp + 730 days, block.timestamp + 1 days)
        );
    }

    function testVaultReleased() public {
        activate(false);
        vault(761, 871, 630 ether, false, type(uint256).max);
        require(!auth.enforced(block.timestamp));
    }

    function testNoDebtMint() public {
        activate(false);
        PairPool(P).ignoreDebt();
        vm.expectRevert(Auth.DebtMismatch.selector);
        vm.prank(B);
        bridge.drawWETH(20 ether);
        check(0);
    }

    function testNoDebtBurn() public {
        activate(false);
        vm.prank(B);
        bridge.drawWETH(20 ether);
        PairToken(W).mint(address(bridge), 20 ether);
        PairPool(P).ignoreDebt();
        vm.expectRevert(Auth.DebtMismatch.selector);
        vm.prank(B);
        bridge.repayWETH(20 ether);
        check(20 ether);
    }

    function testAtomicProviderDraw() public {
        activate(true);
        Deal.Agreement memory a =
            Deal.Agreement(DEED, DEED, DEED, 7, block.timestamp + 730 days, block.timestamp + 1 days);
        bytes memory signatureBytes = hex"1234";
        vm.etch(L, hex"00");
        vm.mockCall(
            L,
            abi.encodeWithSignature("isValidSignature(bytes32,bytes)", deal.agreementDigest(a), signatureBytes),
            abi.encode(bytes4(0x1626ba7e))
        );
        vm.prank(B);
        deal.bindAcceptAndDraw(a, signatureBytes);
        check(20 ether);
        require(auth.drawnWeth() == 20 ether);
    }

    function testAtomicBalletDraw() public {
        deal = Deal(
            deploy(
                "EWBDeedCreditHandshake.sol:EWBDeedCreditHandshake",
                abi.encode(B, address(auth), V.codehash, N.codehash)
            )
        );
        activate(true);
        vm.prank(B);
        deal.bindAndDrawAsBallet(
            Deal.Agreement(DEED, DEED, DEED, 7, block.timestamp + 730 days, block.timestamp + 1 days)
        );
        require(auth.debtWeth() == 20 ether && PairDebt(D).balanceOf(B) == 20 ether && auth.drawnWeth() == 20 ether);
    }

    function testCodelessAccountFailsAtBinding() public {
        configure(false);
        approve(761);
        approve(871);
        vm.etch(auth.boundAccount(871), hex"");
        vm.expectRevert(abi.encodeWithSelector(Auth.MissingBoundAccountApproval.selector, 871));
        bindVault();
    }

    function testNoBalletFallback() public {
        configure(false);
        vm.etch(B, hex"00");
        bytes memory sig = hex"1234";
        bytes32 digest = auth.deedApprovalDigest(DEED, 761);
        vm.mockCall(
            B, abi.encodeWithSignature("isValidSignature(bytes32,bytes)", digest, sig), abi.encode(bytes4(0x1626ba7e))
        );
        require(!auth.verifySigner(761, digest, sig));
    }

    function testSignatureWithdrawal() public {
        activate(false);
        address accountAddress = auth.boundAccount(761);
        vm.mockCall(accountAddress, abi.encodeWithSelector(bytes4(0x1626ba7e)), abi.encode(bytes4(0)));
        require(!auth.enforced(block.timestamp));
    }

    function testHandshakeReportsOutstandingUntilRepaid() public {
        activate(true);
        bind(7);
        accept();
        require(deal.outstandingByLock(7) == 0, "no debt before draw");
        draw();
        require(deal.outstandingByLock(7) == 20 ether, "outstanding after draw");
        require(deal.outstandingByLock(8) == 0, "another lock reads zero");
        require(deal.outstandingByLock(0) == 0, "zero lock reads zero");
        PairToken(W).mint(address(deal), 20 ether);
        vm.prank(B);
        deal.repayWETH(20 ether);
        require(deal.outstandingByLock(7) == 0, "outstanding after repay");
    }

    function testReleaseBlockedWhileHandshakeDebtStands() public {
        activate(true);
        bind(7);
        accept();
        draw();
        vm.warp(block.timestamp + 732 days);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Auth.DebtOutstanding.selector, 20 ether));
        auth.release();
    }

    function testReleaseAfterHandshakeRepaid() public {
        activate(true);
        bind(7);
        accept();
        draw();
        PairToken(W).mint(address(deal), 20 ether);
        vm.prank(B);
        deal.repayWETH(20 ether);
        vm.warp(block.timestamp + 732 days);
        vm.prank(B);
        auth.release();
        require(!auth.locked(), "released after repayment");
    }
}
