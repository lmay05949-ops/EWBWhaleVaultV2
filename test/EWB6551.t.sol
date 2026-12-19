// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBRingFence6551.sol";
import "../contracts/EWBTokenBoundAccount.sol";

interface Vm {
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function deal(address who, uint256 balance) external;
    function etch(address target, bytes calldata code) external;
    function expectRevert(bytes4 selector) external;
    function expectRevert(bytes calldata data) external;
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function getBlockNumber() external returns (uint256);
}

interface IERC721Owner {
    function ownerOf(uint256 tokenId) external view returns (address);
}

contract MockNFT {
    address public immutable holder;
    bool public failOwner;

    constructor(address holder_) {
        holder = holder_;
    }

    function setFail(bool fail) external {
        failOwner = fail;
    }

    function ownerOf(uint256) external view returns (address) {
        require(!failOwner, "ownerOf unavailable");
        return holder;
    }
}

contract MockAccount {
    uint256 private _chainId;
    address private _tokenContract;
    uint256 private _tokenId;

    function setToken(uint256 chainId_, address tokenContract_, uint256 tokenId_) external {
        _chainId = chainId_;
        _tokenContract = tokenContract_;
        _tokenId = tokenId_;
    }

    function token() external view returns (uint256, address, uint256) {
        return (_chainId, _tokenContract, _tokenId);
    }

    receive() external payable {}
}

contract MockRegistry {
    address private immutable _account;

    constructor(address account_) {
        _account = account_;
    }

    function createAccount(address, bytes32, uint256, address, uint256)
        external
        view
        returns (address)
    {
        return _account;
    }

    function account(address, bytes32, uint256, address, uint256)
        external
        view
        returns (address)
    {
        return _account;
    }
}

contract EWB6551Test {
    Vm private constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant HOLDER = address(0xB0B);
    address private constant FORCED = address(0xF0FCED);
    address private constant OTHER = address(0x0BAD);
    uint256 private constant MAX_LOCK = 630 ether;

    EWBRingFence6551 private fence;
    MockNFT private nft;
    MockAccount private account;
    address private impl;

    function setUp() public {
        nft = new MockNFT(HOLDER);
        account = new MockAccount();
        account.setToken(1, address(nft), 1);
        MockRegistry registry = new MockRegistry(address(account));
        vm.etch(0x000000006551c19487814612e58FE06813775758, address(registry).code);
        fence = new EWBRingFence6551(address(0x1234), address(this), bytes32(0));
    }

    function _lock(uint256 tokenId, uint128 face, uint64 expiresAt) private returns (address) {
        if (tokenId != 1) account.setToken(1, address(nft), tokenId);
        return fence.lock(address(nft), tokenId, face, expiresAt);
    }

    function _fund(uint128 amount) private {
        (bool ok,) = address(fence).call{value: amount}("");
        require(ok, "fence did not receive ETH");
    }

    function testWithdrawPaysERC6551AccountNotHolder() public {
        uint128 face = 315 ether;
        uint64 expiresAt = uint64(block.timestamp + 30 days);
        _lock(1, face, expiresAt);
        _fund(face);

        uint256 holderBefore = HOLDER.balance;
        vm.prank(HOLDER);
        fence.withdrawLock(address(nft), 1);

        require(address(account).balance == face, "ERC-6551 account not paid");
        require(HOLDER.balance == holderBefore, "holder EOA paid instead of account");
        require(fence.accountedETH() == 0, "accountedETH not reduced");
        require(fence.lockedFaceETH() == 0, "lockedFaceETH not reduced");
        require(fence.lockCount() == 0, "lockCount not reduced");
    }

    function testWithdrawOnlyStoredHolder() public {
        uint128 face = 1 ether;
        _lock(1, face, uint64(block.timestamp + 30 days));
        _fund(face);

        vm.expectRevert(EWBRingFence6551.NotOwner.selector);
        vm.prank(OTHER);
        fence.withdrawLock(address(nft), 1);
    }

    function testStoredHolderSurvivesUnreadableOwnerOf() public {
        uint128 face = 1 ether;
        _lock(1, face, uint64(block.timestamp + 30 days));
        _fund(face);
        nft.setFail(true);

        vm.prank(HOLDER);
        fence.withdrawLock(address(nft), 1);

        require(address(account).balance == face, "account not paid after ownerOf failed");
    }

    function testLockRefusesUnreadableOwner() public {
        nft.setFail(true);
        vm.expectRevert(EWBRingFence6551.NoHolder.selector);
        fence.lock(address(nft), 1, 1 ether, uint64(block.timestamp + 30 days));
    }

    function testReleasePaysAccountAndStrandsNothing() public {
        uint128 face = 315 ether;
        _lock(1, face, uint64(block.timestamp + 30 days));
        _fund(face);

        fence.release(address(nft), 1);

        require(address(account).balance == face, "account not paid on release");
        require(fence.accountedETH() == 0, "accountedETH stranded");
        require(fence.lockedFaceETH() == 0, "lockedFaceETH stranded");
        require(fence.unbackedETH() == 0, "unbackedETH not zero");

        vm.expectRevert(EWBRingFence6551.AlreadyReleased.selector);
        fence.release(address(nft), 1);
        vm.expectRevert(EWBRingFence6551.AlreadyReleased.selector);
        vm.prank(HOLDER);
        fence.withdrawLock(address(nft), 1);
    }

    function testSeizeSettlesToConfiguredRecipient() public {
        uint128 face = 315 ether;
        uint64 expiresAt = uint64(block.timestamp + 30 days);
        _lock(1, face, expiresAt);
        _fund(face);

        vm.warp(expiresAt + 1);
        fence.seize(address(nft), 1);

        vm.expectRevert(EWBRingFence6551.LienIsSeized.selector);
        vm.prank(HOLDER);
        fence.withdrawLock(address(nft), 1);

        vm.expectRevert(EWBRingFence6551.ZeroRecipient.selector);
        fence.settleSeizure(address(nft), 1);

        vm.expectRevert(EWBRingFence6551.ZeroRecipient.selector);
        fence.setSeizureRecipient(address(0));

        fence.setSeizureRecipient(FORCED);
        fence.settleSeizure(address(nft), 1);

        require(FORCED.balance == face, "configured seizure recipient not paid");
        require(fence.accountedETH() == 0, "accountedETH stranded on seizure");
        require(fence.lockedFaceETH() == 0, "lockedFaceETH stranded on seizure");

        vm.expectRevert(EWBRingFence6551.AlreadyReleased.selector);
        fence.settleSeizure(address(nft), 1);
    }

    function testSettleRequiresSeizure() public {
        _lock(1, 1 ether, uint64(block.timestamp + 30 days));
        fence.setSeizureRecipient(FORCED);
        vm.expectRevert(EWBRingFence6551.NotSeized.selector);
        fence.settleSeizure(address(nft), 1);
    }

    function testForcedEthIsNotPaidOut() public {
        uint128 face = 100 ether;
        _lock(1, face, uint64(block.timestamp + 30 days));
        _fund(face);
        vm.deal(address(fence), address(fence).balance + 50 ether);

        vm.prank(HOLDER);
        fence.withdrawLock(address(nft), 1);

        require(address(account).balance == face, "forced ETH was paid out");
        require(address(fence).balance == 50 ether, "forced ETH left the fence");
        require(fence.unbackedETH() == 50 ether, "unbackedETH does not report forced ETH");
        require(fence.backedETH() == 0, "backedETH not zero after payout");
    }

    function testReceiveOnlyUpToLockedFace() public {
        vm.expectRevert(
            abi.encodeWithSelector(EWBRingFence6551.NotLockBacked.selector, 1 ether, 0)
        );
        _fund(1 ether);

        _lock(1, 1 ether, uint64(block.timestamp + 30 days));
        _fund(1 ether);
        vm.expectRevert(
            abi.encodeWithSelector(EWBRingFence6551.NotLockBacked.selector, 2 ether, 1 ether)
        );
        _fund(1 ether);
    }

    function _fork() private {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
    }

    function testForkBothAccountsBind636And640() public {
        _fork();
        if (block.chainid == 1) {
            address nftContract = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
            IERC6551Registry registry =
                IERC6551Registry(0x000000006551c19487814612e58FE06813775758);
            EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();

            uint256[2] memory ids = [uint256(636), uint256(640)];
            for (uint256 i = 0; i < ids.length; i++) {
                uint256 id = ids[i];
                address derived = registry.account(
                    address(implementation), bytes32(0), 1, nftContract, id
                );
                address created = registry.createAccount(
                    address(implementation), bytes32(0), 1, nftContract, id
                );
                require(created == derived, "created account differs from derived");
                (uint256 chainId, address tokenContract, uint256 tokenId) =
                    IERC6551Token(created).token();
                require(chainId == 1, "wrong chain binding");
                require(tokenContract == nftContract, "wrong token contract binding");
                require(tokenId == id, "wrong token id binding");
                address holder = IERC721Owner(nftContract).ownerOf(id);
                require(holder != address(0), "token has no holder on the fork");
                require(
                    EWBTokenBoundAccount(payable(created)).owner() == holder,
                    "account owner is not the current holder"
                );
            }
        }
    }

    // Read-only Mainnet-fork proof: with the real registry and the real EWB NFT,
    // a withdrawal reaches the ERC-6551 account, not the holder. Set
    // FORK_RPC_URL to run it; it is skipped when the variable is empty.
    function testForkWithdrawReachesERC6551Account() public {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);

        address nftContract = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
        address holder = IERC721Owner(nftContract).ownerOf(636);
        require(holder != address(0), "token 636 has no holder on the fork");

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        EWBRingFence6551 forkFence =
            new EWBRingFence6551(address(implementation), address(this), bytes32(0));

        vm.deal(address(this), 10 ether);
        address forkAccount = forkFence.lock(
            nftContract, 636, 1 ether, uint64(block.timestamp + 30 days)
        );
        require(forkAccount.code.length != 0, "account has no code on the fork");

        (bool ok,) = address(forkFence).call{value: 1 ether}("");
        require(ok, "fork fence did not receive ETH");

        uint256 accountBefore = forkAccount.balance;
        uint256 holderBefore = holder.balance;
        vm.prank(holder);
        forkFence.withdrawLock(nftContract, 636);

        require(forkAccount.balance - accountBefore == 1 ether, "ETH did not reach the ERC-6551 account");
        require(holder.balance == holderBefore, "ETH went to the holder EOA instead");
    }
}
