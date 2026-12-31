// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedRightsVault as Vault} from "../contracts/EWBUnmintedRightsVault.sol";
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";
import {EWBCreditBridge as CreditBridge} from "../contracts/EWBCreditBridge.sol";
import {VmPair} from "./DualApproval.t.sol";

contract VaultMockUsdc {
    uint8 public constant decimals = 6;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount || balanceOf[from] < amount) return false;
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract UnmintedRightsVaultTest {
    VmPair constant vm = VmPair(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant B = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant N = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant O = address(0x2222);
    address constant R = 0x000000006551c19487814612e58FE06813775758;
    bytes32 constant DEED = keccak256("deed fixture v1");
    address public constant provider = address(0x1234);
    Vault vault;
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
        vm.mockCall(authority.WETH_DEBT(), abi.encodeWithSignature("balanceOf(address)", provider), abi.encode(0));
        vm.prank(B);
        authority.setImplementationApproval(impl, true);
        vm.prank(B);
        authority.setRecorder(address(this));
        vm.mockCall(authority.ORACLE(), abi.encodeWithSignature("getFloorPriceETH()"), abi.encode(4.29 ether));
    }

    function ids() internal pure returns (uint256[] memory out) {
        out = new uint256[](2);
        out[0] = 761;
        out[1] = 871;
    }

    function testVaultOwnedByBallet() public {
        require(vault.owner() == B && vault.controller() == B);
        require(!vault.paused(), "vault is never paused");
        require(authority.balletControlsMintingRights());
    }

    function testTokenTiersFixedToEpic() public {
        (uint8 tier, bool assigned) = vault.tokenTiers(761);
        require(tier == 0 && assigned);
        (tier, assigned) = vault.tokenTiers(871);
        require(tier == 0 && assigned);
        (tier, assigned) = vault.tokenTiers(636);
        require(tier == 0 && !assigned);
    }

    function testCalculateFaceValueMatchesTheDeed() public {
        uint256[] memory one = new uint256[](1);
        one[0] = 761;
        (uint256 faceOne, uint256 usdOne) = vault.calculateFaceValue(one);
        require(faceOne == 315 ether && usdOne == 315 ether * 1500, "single right face");
        (uint256 faceBoth, uint256 usdBoth) = vault.calculateFaceValue(ids());
        require(faceBoth == 630 ether && usdBoth == 630 ether * 1500, "combined face");

        uint256[] memory none = new uint256[](0);
        vm.expectRevert(Vault.NoTokens.selector);
        vault.calculateFaceValue(none);

        one[0] = 636;
        vm.expectRevert(abi.encodeWithSelector(Vault.TierNotAssigned.selector, 636));
        vault.calculateFaceValue(one);

        vm.mockCall(O, abi.encodeWithSignature("getETHUSDPrice()"), abi.encode(0));
        vm.expectRevert(Vault.OracleUnavailable.selector);
        vault.calculateFaceValue(ids());
    }

    function testLockRecordsTheDeed() public {
        vm.prank(B);
        uint256 id = vault.lockDeedRights(ids(), "EWB 730-day minting-rights deed", block.timestamp + 730 days);
        require(id == 1 && vault.lockCount() == 1);
        (uint256[] memory t, uint256 face, uint256 usd,, uint256 expiry, bool active, string memory purpose) =
            vault.getLock(1);
        require(t.length == 2 && t[0] == 761 && t[1] == 871);
        require(face == 630 ether && usd == 630 ether * 1500);
        require(expiry == block.timestamp + 730 days && active);
        require(keccak256(bytes(purpose)) == keccak256("EWB 730-day minting-rights deed"));
        require(vault.isMintingRightLocked(761) && vault.isMintingRightLocked(871));
        require(vault.totalLockedFaceETH() == 630 ether);
    }

    function testOnlyBalletCanLock() public {
        vm.expectRevert(Vault.NotOwner.selector);
        vault.lockDeedRights(ids(), "deed", block.timestamp + 730 days);
    }

    function testRejectsWrongRights() public {
        uint256[] memory wrong = new uint256[](2);
        wrong[0] = 761;
        wrong[1] = 636;
        vm.prank(B);
        vm.expectRevert(Vault.WrongRights.selector);
        vault.lockDeedRights(wrong, "deed", block.timestamp + 730 days);
    }

    function testRejectsMintedRight() public {
        vm.mockCall(N, abi.encodeWithSignature("ownerOf(uint256)", 761), abi.encode(B));
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.RightMinted.selector, 761));
        vault.lockDeedRights(ids(), "deed", block.timestamp + 730 days);
    }

    function testRejectsUnknownOwnerFailure() public {
        vm.mockCallRevert(N, abi.encodeWithSignature("ownerOf(uint256)", 761), hex"11223344");
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.UnknownOwnerFailure.selector, 761));
        vault.lockDeedRights(ids(), "deed", block.timestamp + 730 days);
    }

    function testRejectsShortTerm() public {
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.TermTooShort.selector, block.timestamp + 729 days));
        vault.lockDeedRights(ids(), "deed", block.timestamp + 729 days);
    }

    function testRejectsDuplicatePledge() public {
        vm.prank(B);
        vault.lockDeedRights(ids(), "deed", block.timestamp + 730 days);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.RightAlreadyLocked.selector, 761));
        vault.lockDeedRights(ids(), "second deed", block.timestamp + 730 days);
    }

    function testUnlockNeedsExpiryAndAuthorityRelease() public {
        vm.prank(B);
        vault.lockDeedRights(ids(), "deed", block.timestamp + 730 days);
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.LockNotExpired.selector, 1, block.timestamp + 730 days));
        vault.unlockDeedRights(1);

        // Wire the authority and lock it so release is authoritative.
        vm.prank(B);
        vault.setDeedAuthority(address(authority));
        a = account(761);
        b = account(871);
        vm.prank(B);
        a.configureDeedRole(address(authority), B);
        vm.prank(B);
        b.configureDeedRole(address(authority), B);
        vm.prank(B);
        authority.approveDeedByController(DEED, 761);
        vm.prank(B);
        authority.approveDeedByController(DEED, 871);
        vm.prank(B);
        authority.bindLock(1, DEED);
        require(authority.locked());

        vm.warp(block.timestamp + 730 days);
        // Expiry reached, but the deed authority is still locked: vault refuses.
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.LockNotExpired.selector, 1, block.timestamp));
        vault.unlockDeedRights(1);

        vm.prank(B);
        authority.release();
        vm.prank(B);
        vault.unlockDeedRights(1);
        require(!vault.isMintingRightLocked(761));
        // Links stay: the right cannot be pledged again.
        vm.prank(B);
        vm.expectRevert(abi.encodeWithSelector(Vault.RightAlreadyLocked.selector, 761));
        vault.lockDeedRights(ids(), "third deed", block.timestamp + 730 days);
    }

    function testVaultIsCompatibleWithTheAuthority() public {
        vm.prank(B);
        vault.lockDeedRights(ids(), "EWB 730-day minting-rights deed", block.timestamp + 731 days);
        a = account(761);
        b = account(871);
        vm.prank(B);
        a.configureDeedRole(address(authority), B);
        vm.prank(B);
        b.configureDeedRole(address(authority), B);
        vm.prank(B);
        authority.approveDeedByController(DEED, 761);
        vm.prank(B);
        authority.approveDeedByController(DEED, 871);
        vm.prank(B);
        authority.bindLock(1, DEED);
        require(authority.enforced(block.timestamp));
        (,,,, uint256 expiry,,) = vault.getLock(1);
        require(authority.expiresAt() == expiry);
        require(authority.deedHash() == DEED);
        require(authority.deedValueEth() == 630 ether);
    }

    function testBridgeFinanceAgainstRealVaultAndDeedAuthority() public {
        vm.prank(B);
        vault.lockDeedRights(ids(), "EWB 730-day minting-rights deed", block.timestamp + 730 days);
        a = account(761);
        b = account(871);
        vm.prank(B);
        a.configureDeedRole(address(authority), B);
        vm.prank(B);
        b.configureDeedRole(address(authority), B);
        vm.prank(B);
        authority.approveDeedByController(DEED, 761);
        vm.prank(B);
        authority.approveDeedByController(DEED, 871);
        vm.prank(B);
        authority.bindLock(1, DEED);

        // The fresh tiered oracle answers the bridge's valuation path.
        vm.mockCall(O, abi.encodeWithSignature("TIER_COUNT()"), abi.encode(uint256(4)));
        vm.mockCall(O, abi.encodeWithSignature("getTierFloorETH(uint8)"), abi.encode(315 ether));

        VaultMockUsdc usdc = new VaultMockUsdc();
        CreditBridge bridge = new CreditBridge();
        bridge.setVault(address(vault));
        bridge.setOracle(O);
        bridge.setUsdc(address(usdc));
        bridge.setFundingAddress(address(0xF00D));
        bridge.setMaxPerLockUsdc(10_000e6);
        bridge.setTermSeconds(730 days);
        bridge.setDeedAuthority(address(authority));

        (uint256 fEth, uint256 fUsd, uint256 fFloor, uint256 ethUsd, uint256 maxCredit) = bridge.verifyLock(1);
        require(fEth == 630 ether && fUsd == 630 ether * 1500, "bridge face");
        require(fFloor == 315 ether && ethUsd == 1500 ether, "bridge valuation");
        require(maxCredit == 283_500e6, "bridge max credit");

        address provider = address(0xF00D);
        address borrower = address(0xB0B);
        usdc.mint(provider, 20_000e6);
        vm.prank(provider);
        usdc.approve(address(bridge), type(uint256).max);

        uint256 loanId = bridge.finance(1, borrower, 10_000e6);
        require(loanId == 1 && usdc.balanceOf(borrower) == 10_000e6, "first draw");
        require(bridge.outstandingByLock(1) == 10_000e6, "debt recorded");

        usdc.mint(borrower, 10_000e6);
        vm.prank(borrower);
        usdc.approve(address(bridge), 10_000e6);
        vm.prank(borrower);
        bridge.repay(loanId, 10_000e6);
        bridge.reconcileRound(1);
        require(bridge.roundState(1) == 2 && bridge.canUnlock(1), "round reconciled");
        require(bridge.nextRoundAllowed(1), "repeat round allowed");

        uint256 secondLoan = bridge.finance(1, borrower, 5_000e6);
        require(secondLoan == 2 && bridge.roundsByLock(1) == 2, "repeat round");
    }
}
