// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;
import "../contracts/EWB5919AaveHandshake.sol";

interface Vm5919 {
    function chainId(uint256) external;
    function prank(address) external;
    function warp(uint256) external;
    function expectRevert() external;
    function etch(address, bytes calldata) external;
    function mockCall(address, bytes calldata, bytes calldata) external;
}

contract EWB5919HandshakeTest {
    Vm5919 constant vm = Vm5919(address(uint160(uint256(keccak256("hevm cheat code")))));
    EWB5919AaveHandshake h;
    address constant lender = address(12345);
    address account;
    bytes32 constant doc = keccak256("test only");

    function setUp() public {
        vm.chainId(1);
        h = new EWB5919AaveHandshake();
        account = h.ACCOUNT();
        vm.etch(account, hex"00");
        vm.etch(h.IMPLEMENTATION(), hex"00");
        vm.mockCall(account, abi.encodeWithSignature("token()"), abi.encode(1, h.NFT(), 5919));
        vm.mockCall(account, abi.encodeWithSignature("owner()"), abi.encode(h.BALLET()));
        vm.mockCall(h.NFT(), abi.encodeWithSignature("ownerOf(uint256)", 5919), abi.encode(h.BALLET()));
    }

    function offer() internal {
        vm.prank(account);
        h.propose(lender, doc, doc);
    }

    function agree() internal {
        offer();
        bytes32 digest = h.commitment();
        vm.prank(lender);
        h.accept(digest);
    }

    function testNoWalletProposal() public {
        vm.expectRevert();
        h.propose(lender, doc, doc);
    }

    function testNoCode() public {
        vm.etch(account, hex"");
        require(!h.bound());
    }

    function testWrongNetwork() public {
        vm.chainId(10);
        require(!h.bound());
    }

    function testWrongToken() public {
        vm.mockCall(account, abi.encodeWithSignature("token()"), abi.encode(1, h.NFT(), 761));
        require(!h.bound());
    }

    function testWrongProvider() public {
        offer();
        bytes32 digest = h.commitment();
        vm.expectRevert();
        h.accept(digest);
    }

    function testWrongTerms() public {
        offer();
        vm.expectRevert();
        vm.prank(lender);
        h.accept(doc);
    }

    function testExpiry() public {
        agree();
        require(h.activeConsent());
        vm.warp(h.expiresAt());
        require(!h.activeConsent());
    }

    function testCancel() public {
        agree();
        vm.prank(lender);
        h.cancel();
        require(!h.activeConsent());
    }

    function testReplay() public {
        agree();
        bytes32 digest = h.commitment();
        vm.expectRevert();
        vm.prank(lender);
        h.accept(digest);
    }

    function testTransfer() public {
        agree();
        vm.mockCall(h.NFT(), abi.encodeWithSignature("ownerOf(uint256)", 5919), abi.encode(lender));
        require(!h.activeConsent());
    }

    function testConsentWithoutCredit() public {
        agree();
        address debt = address(9876);
        vm.etch(debt, hex"00");
        uint256[15] memory reserve;
        reserve[10] = uint160(debt);
        vm.mockCall(h.POOL(), abi.encodeWithSignature("getReserveData(address)", h.WETH()), abi.encode(reserve));
        vm.mockCall(debt, abi.encodeWithSignature("borrowAllowance(address,address)", lender, account), abi.encode(0));
        vm.mockCall(
            h.POOL(),
            abi.encodeWithSignature("getUserAccountData(address)", lender),
            abi.encode(0, 0, 0, 0, 0, type(uint256).max)
        );
        (address token, uint256 limit, uint256 collateral, uint256 available,) = h.aaveStatus();
        require(h.activeConsent() && token == debt && limit == 0 && collateral == 0 && available == 0);
    }
}
