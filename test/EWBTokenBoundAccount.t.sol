// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBTokenBoundAccount.sol";

interface VmAccount {
    function prank(address sender) external;
    function etch(address target, bytes calldata code) external;
    function expectRevert(bytes4 selector) external;
    function addr(uint256 privateKey) external returns (address);
    function sign(uint256 privateKey, bytes32 digest)
        external
        returns (uint8 v, bytes32 r, bytes32 s);
}

contract MockBoundNFT {
    address public owner;

    function setOwner(address newOwner) external {
        owner = newOwner;
    }

    function ownerOf(uint256) external view returns (address) {
        return owner;
    }
}

// Unit tests with the ERC-6551 account footer written directly into the
// account's code: no fork, no wallet, no deployment.
contract EWBTokenBoundAccountTest {
    VmAccount private constant vm = VmAccount(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    uint256 private constant HOLDER_KEY = 0xA11CE;
    uint256 private constant SIGNER_KEY = 0xB0B;
    uint256 private constant NEW_KEY = 0xC0FFEE;

    address private constant ACCOUNT = 0xa11ce00000000000000000000000000000000001;
    uint256 private constant TOKEN_ID = 636;

    MockBoundNFT private nft;
    EWBTokenBoundAccount private account;

    function setUp() public {
        nft = new MockBoundNFT();
        nft.setOwner(vm.addr(HOLDER_KEY));

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        bytes memory code = abi.encodePacked(
            hex"363d3d373d3d3d363d73",
            bytes20(address(implementation)),
            hex"5af43d82803e903d91602b57fd5bf3",
            bytes32(0),
            bytes32(uint256(block.chainid)),
            bytes32(uint256(uint160(address(nft)))),
            bytes32(TOKEN_ID)
        );
        vm.etch(ACCOUNT, code);
        account = EWBTokenBoundAccount(payable(ACCOUNT));
    }

    function testTokenReadsFooter() public {
        (uint256 chainId, address tokenContract, uint256 tokenId) = account.token();
        require(chainId == block.chainid, "wrong chain");
        require(tokenContract == address(nft), "wrong token contract");
        require(tokenId == TOKEN_ID, "wrong token id");
    }

    function testSignerValidForNamingHolder() public {
        address holder = vm.addr(HOLDER_KEY);
        address signer = vm.addr(SIGNER_KEY);
        vm.prank(holder);
        account.setSigner(signer);
        require(account.signerHolder() == holder, "signer holder not recorded");
        require(account.isValidSigner(signer, "") == 0x523e3260, "signer not valid");
        require(account.isValidSigner(holder, "") == 0x523e3260, "holder not valid");
    }

    function testSignerInvalidAfterTransfer() public {
        address holder = vm.addr(HOLDER_KEY);
        address signer = vm.addr(SIGNER_KEY);
        address newHolder = vm.addr(NEW_KEY);
        vm.prank(holder);
        account.setSigner(signer);

        nft.setOwner(newHolder);

        require(account.isValidSigner(signer, "") == bytes4(0), "old signer survived transfer");
        require(account.isValidSigner(holder, "") == bytes4(0), "old holder survived transfer");
        require(account.isValidSigner(newHolder, "") == 0x523e3260, "new holder not valid");

        vm.expectRevert(EWBTokenBoundAccount.NotOwner.selector);
        vm.prank(signer);
        account.execute(address(0xBEEF), 0, "", 0);
    }

    function testOnlyHolderCanSetSigner() public {
        address holder = vm.addr(HOLDER_KEY);
        address other = address(0x1234);
        vm.expectRevert(EWBTokenBoundAccount.NotOwner.selector);
        vm.prank(other);
        account.setSigner(other);

        vm.prank(holder);
        account.setSigner(address(0));
        require(account.signer() == address(0), "signer not cleared");
    }

    function testExecuteValidForSignerAndBumpsState() public {
        address holder = vm.addr(HOLDER_KEY);
        address signer = vm.addr(SIGNER_KEY);
        vm.prank(holder);
        account.setSigner(signer);

        vm.prank(signer);
        account.execute(address(0xBEEF), 0, "", 0);
        require(account.state() == 1, "state not bumped");
    }

    function testSignatureValidForSignerAndInvalidAfterTransfer() public {
        address holder = vm.addr(HOLDER_KEY);
        address signer = vm.addr(SIGNER_KEY);
        address newHolder = vm.addr(NEW_KEY);
        bytes32 digest = keccak256("ewb-signing-test");

        vm.prank(holder);
        account.setSigner(signer);

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(SIGNER_KEY, digest);
        bytes memory sig = abi.encodePacked(r, s, v);
        require(
            account.isValidSignature(digest, sig) == 0x1626ba7e,
            "signer signature rejected while holder owns"
        );

        nft.setOwner(newHolder);
        require(
            account.isValidSignature(digest, sig) == bytes4(0),
            "old signer signature survived transfer"
        );

        (v, r, s) = vm.sign(NEW_KEY, digest);
        sig = abi.encodePacked(r, s, v);
        require(
            account.isValidSignature(digest, sig) == 0x1626ba7e,
            "new holder signature rejected"
        );
    }
    function testSelfHeldDeedSignature() public {
        vm.prank(vm.addr(HOLDER_KEY));
        account.setSigner(vm.addr(SIGNER_KEY));
        nft.setOwner(ACCOUNT);
        bytes32 digest = keccak256("self-held-deed");
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(SIGNER_KEY, digest);
        require(account.isValidSignature(digest, abi.encodePacked(r,s,v)) == 0x1626ba7e, "registered signer rejected");
        (v,r,s) = vm.sign(NEW_KEY, digest);
        require(account.isValidSignature(digest, abi.encodePacked(r,s,v)) == bytes4(0), "unauthorized signer accepted");
    }
}
