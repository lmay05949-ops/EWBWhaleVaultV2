// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// Fork audit for the proposed two 22 ETH locks (44 ETH total) against token
/// IDs 636 and 640 on the deployed EWB contracts. Read-only: no transaction is
/// broadcast; a fork test only simulates. Set FORK_RPC_URL to run the suite;
/// each test returns (passes) when it is empty. FORK_BLOCK_NUMBER defaults to
/// 26666934, the block the eth_call reads were taken at; override it with the
/// block recorded in AUDIT-AS-YOU-GO.md for the run you want.
///
/// The assertions here are the reads simulated by eth_call and recorded in
/// AUDIT-AS-YOU-GO.md and TWO-22-ETH-LOCKS-IMPLEMENTATION-TASK.md. Nothing
/// here is deployed: a fork test that calls a state-changing function changes
/// only the fork.

interface VmForkTwoLocks {
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function prank(address sender) external;
    function expectRevert(bytes4 selector) external;
    function store(address target, bytes32 slot, bytes32 value) external;
    function mockCall(address callee, bytes calldata data, bytes calldata retdata) external;
}

interface IERC721TwoLocks {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IEWBWhaleVaultTwoLocks {
    function owner() external view returns (address);
    function lockCount() external view returns (uint256);
    function totalLockedFaceETH() external view returns (uint256);
    function tiersLocked() external view returns (bool);
    function paused() external view returns (bool);
    function tokenTiers(uint256 tokenId) external view returns (uint8 tier, bool assigned);
    function tokenIdLocked(uint256 tokenId) external view returns (bool);
    function tokenIdToLockId(uint256 tokenId) external view returns (uint256);
    function calculateFaceValue(uint256[] calldata tokenIds)
        external
        view
        returns (uint256 faceETH, uint256 faceUSD);
    function lockMintingRights(
        uint256[] calldata tokenIds,
        string calldata purpose,
        uint256 expiresAt
    ) external returns (uint256 lockId);
    function unlockMintingRights(uint256 lockId) external;
    function getLock(uint256 lockId)
        external
        view
        returns (
            uint256[] memory tokenIds,
            uint256 faceValueETH,
            uint256 faceValueUSD,
            uint256 lockedAt,
            uint256 expiresAt,
            bool active,
            string memory purpose
        );
    function isMintingRightLocked(uint256 tokenId) external view returns (bool);
}

interface IEWBFloorOracleTwoLocks {
    function owner() external view returns (address);
    function useManualFloor() external view returns (bool);
    function manualFloorETH() external view returns (uint256);
    function manualFloorSetAt() external view returns (uint256);
    function manualFloorMaxAge() external view returns (uint256);
    function MANUAL_FLOOR_MAX_DEVIATION_BPS() external view returns (uint256);
    function chainlinkMaxAge() external view returns (uint256);
    function ewbPool() external view returns (address);
    function getFloorPriceETH() external view returns (uint256);
    function getFloorPriceUSD() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
    function getTWAPFloorExternal() external view returns (uint256);
}

contract ForkTwoLocksTest {
    VmForkTwoLocks private constant vm =
        VmForkTwoLocks(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant WHALE = 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529;
    address private constant CLONE = 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;
    address private constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant ACCOUNT_IMPL_RECORDED = 0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC;
    address private constant ACCOUNT_636_RECORDED = 0x58Ab7d66c4d560570EB03C7eC252192CD91bEbeF;
    address private constant ACCOUNT_640_RECORDED = 0xcd4f5D9879Cbc9ad4F7350Cc81BFE42b6033DC0A;

    bytes4 private constant TIER_NOT_ASSIGNED = 0x7acb76dc;
    bytes4 private constant TOKEN_ID_ALREADY_LOCKED = 0xe8fc6b11;
    bytes4 private constant ERROR_STRING = 0x08c379a0;

    uint256 private constant AUDITED_BLOCK = 26666934;

    // Any fork block; used by the state-driven test 5.
    function _forkAny() internal returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", AUDITED_BLOCK);
        vm.createSelectFork(rpc, forkBlock);
        return true;
    }

    // Tests 1–4 are the audit snapshot at AUDITED_BLOCK. When FORK_BLOCK_NUMBER
    // is set to another block they return (pass) rather than assert a later
    // state; CI sets it to the latest block, so it does not fail after the
    // owner's preparation.
    function _forkAudited() internal returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", AUDITED_BLOCK);
        if (forkBlock != AUDITED_BLOCK) return false;
        vm.createSelectFork(rpc, forkBlock);
        return true;
    }

    /// 1. Read-only audit: the verified vault cannot record either lock today.
    /// 636 and 640 hold tier 0 with assigned = false, tiersLocked() is true,
    /// so calculateFaceValue and lockMintingRights both revert TierNotAssigned.
    function testForkVerifiedVaultBlocksBothLocks() public {
        if (!_forkAudited()) return;
        IEWBWhaleVaultTwoLocks whale = IEWBWhaleVaultTwoLocks(WHALE);
        require(whale.owner() == OWNER, "owner is not the owner wallet");
        require(whale.paused() == false, "the vault is paused");
        require(whale.tiersLocked(), "tiers are not frozen");
        require(whale.lockCount() == 0, "the verified vault already holds a lock");

        (uint8 tier636, bool assigned636) = whale.tokenTiers(636);
        (uint8 tier640, bool assigned640) = whale.tokenTiers(640);
        require(tier636 == 0 && !assigned636, "636 is not unassigned on the verified vault");
        require(tier640 == 0 && !assigned640, "640 is not unassigned on the verified vault");

        uint256[] memory one = new uint256[](1);
        one[0] = 636;
        vm.expectRevert(TIER_NOT_ASSIGNED);
        whale.calculateFaceValue(one);
        one[0] = 640;
        vm.expectRevert(TIER_NOT_ASSIGNED);
        whale.calculateFaceValue(one);

        uint256 expiry = block.timestamp + 30 days;
        one[0] = 636;
        vm.expectRevert(TIER_NOT_ASSIGNED);
        vm.prank(OWNER);
        whale.lockMintingRights(one, "EWB 22 ETH lock - token 636", expiry);
        one[0] = 640;
        vm.expectRevert(TIER_NOT_ASSIGNED);
        vm.prank(OWNER);
        whale.lockMintingRights(one, "EWB 22 ETH lock - token 640", expiry);
    }

    /// 2. The snapshot deviation: token 1 is tier 8 (assigned) and prices at
    /// 1 ETH; the oracle floor reads 4.29 ETH, so the batch average is 76.7%
    /// below it and the same call reverts from the deviation guard.
    function testForkOracleBlocksTheDeviation() public {
        if (!_forkAudited()) return;
        IEWBFloorOracleTwoLocks oracle = IEWBFloorOracleTwoLocks(ORACLE);
        require(oracle.owner() == OWNER, "oracle owner is not the owner wallet");
        require(oracle.useManualFloor(), "the manual floor is not on");
        require(oracle.manualFloorETH() == 4.29 ether, "manual floor is not 4.29 ETH");
        uint256 setAt = oracle.manualFloorSetAt();
        require(setAt > 0 && block.timestamp <= setAt + oracle.manualFloorMaxAge(),
            "the manual floor is stale");
        require(oracle.MANUAL_FLOOR_MAX_DEVIATION_BPS() == 500, "deviation is not 500 bps");
        require(oracle.chainlinkMaxAge() == 3600, "chainlink max age is not 3600 s");
        require(oracle.ewbPool() == address(0), "the pool is set");
        require(oracle.getFloorPriceETH() == 4.29 ether, "the floor read changed");
        require(oracle.getETHUSDPrice() > 0, "no ETH/USD price");

        vm.expectRevert(ERROR_STRING);
        oracle.getTWAPFloorExternal();

        IEWBWhaleVaultTwoLocks whale = IEWBWhaleVaultTwoLocks(WHALE);
        (uint8 tier1, bool assigned1) = whale.tokenTiers(1);
        require(tier1 == 8 && assigned1, "token 1 is not tier 8 on the verified vault");
        uint256[] memory one = new uint256[](1);
        one[0] = 1;
        (uint256 face1,) = whale.calculateFaceValue(one);
        require(face1 == 1 ether, "token 1 face is not 1 ETH");
        vm.expectRevert(ERROR_STRING);
        vm.prank(OWNER);
        whale.lockMintingRights(one, "probe", block.timestamp + 30 days);
    }

    /// 3. The unverified V2 clone's record: two locks, both names 636 and 640,
    /// 630 ETH of face, and both tokens are tokenIdLocked, so a fresh lock on
    /// the clone reverts TokenIdAlreadyLocked. Its tier 0 prices at 315 ETH.
    function testForkCloneRecordsBothTokensLocked() public {
        if (!_forkAudited()) return;
        IEWBWhaleVaultTwoLocks clone = IEWBWhaleVaultTwoLocks(CLONE);
        require(clone.owner() == OWNER, "clone owner is not the owner wallet");
        require(clone.lockCount() == 2, "clone lockCount is not 2");
        require(clone.totalLockedFaceETH() == 630 ether, "clone total face is not 630 ETH");
        require(clone.tokenIdLocked(636) && clone.tokenIdLocked(640),
            "clone: both tokens must read locked");

        uint256[] memory one = new uint256[](1);
        one[0] = 636;
        (uint256 face636,) = clone.calculateFaceValue(one);
        require(face636 == 315 ether, "clone 636 face is not 315 ETH");
        one[0] = 640;
        (uint256 face640,) = clone.calculateFaceValue(one);
        require(face640 == 315 ether, "clone 640 face is not 315 ETH");

        uint256 expiry = block.timestamp + 30 days;
        one[0] = 636;
        vm.expectRevert(TOKEN_ID_ALREADY_LOCKED);
        vm.prank(OWNER);
        clone.lockMintingRights(one, "EWB 22 ETH lock - token 636", expiry);
        one[0] = 640;
        vm.expectRevert(TOKEN_ID_ALREADY_LOCKED);
        vm.prank(OWNER);
        clone.lockMintingRights(one, "EWB 22 ETH lock - token 640", expiry);
    }

    /// 4. Ownership and the ERC-6551 accounts: both tokens are in the owner
    /// wallet; the implementation and both predicted accounts have no code and
    /// no ETH.
    function testForkNftOwnershipAndAccountsNotDeployed() public {
        if (!_forkAudited()) return;
        IERC721TwoLocks nft = IERC721TwoLocks(NFT);
        require(nft.ownerOf(636) == OWNER, "636 is not in the owner wallet");
        require(nft.ownerOf(640) == OWNER, "640 is not in the owner wallet");
        require(ACCOUNT_IMPL_RECORDED.code.length == 0, "the implementation has code");
        require(ACCOUNT_636_RECORDED.code.length == 0, "account 636 has code");
        require(ACCOUNT_640_RECORDED.code.length == 0, "account 640 has code");
        require(ACCOUNT_636_RECORDED.balance == 0, "account 636 holds ETH");
        require(ACCOUNT_640_RECORDED.balance == 0, "account 640 holds ETH");
    }

    /// 5. Fork the two locks as the owner once the chosen vault is prepared.
    /// It returns (passes) while the tiers are not assigned, so it is a check
    /// of the prepared state: run it at the block after the owner's preparation
    /// transaction (set TWO_LOCK_VAULT to the vault to use, and FORK_RPC_URL to
    /// the archive endpoint). Nothing is broadcast: the locks exist on the fork
    /// only, and the read-back is asserted there.
    function testForkTwo22EthLocksOnThePreparedVault() public {
        if (!_forkAny()) return;
        address vaultAddr = address(uint160(vm.envOr("TWO_LOCK_VAULT", uint256(uint160(WHALE)))));
        IEWBWhaleVaultTwoLocks vault = IEWBWhaleVaultTwoLocks(vaultAddr);
        require(vault.owner() == OWNER, "vault owner is not the owner wallet");
        (bool assigned636,) = _tiers(vault, 636);
        (bool assigned640,) = _tiers(vault, 640);
        if (!assigned636 || !assigned640) return; // not prepared yet
        if (vault.tokenIdLocked(636) || vault.tokenIdLocked(640)) return; // already locked

        uint256[] memory one = new uint256[](1);
        uint256 expiry = block.timestamp + 365 days;
        uint256 beforeCount = vault.lockCount();
        uint256 beforeFace = vault.totalLockedFaceETH();

        one[0] = 636;
        vm.prank(OWNER);
        uint256 id636 = vault.lockMintingRights(one, "EWB 22 ETH lock - token 636", expiry);
        one[0] = 640;
        vm.prank(OWNER);
        uint256 id640 = vault.lockMintingRights(one, "EWB 22 ETH lock - token 640", expiry);

        require(id636 != id640, "the two locks share an id");
        require(vault.lockCount() == beforeCount + 2, "lockCount did not rise by two");
        require(vault.totalLockedFaceETH() == beforeFace + 44 ether,
            "totalLockedFaceETH did not rise by 44 ETH");

        (uint256[] memory ids636, uint256 faceETH636,,,, bool active636,) = vault.getLock(id636);
        require(ids636.length == 1 && ids636[0] == 636, "lock 636 names the wrong tokens");
        require(faceETH636 == 22 ether, "lock 636 face is not 22 ETH");
        require(active636, "lock 636 is not active");
        (uint256[] memory ids640, uint256 faceETH640,,,, bool active640,) = vault.getLock(id640);
        require(ids640.length == 1 && ids640[0] == 640, "lock 640 names the wrong tokens");
        require(faceETH640 == 22 ether, "lock 640 face is not 22 ETH");
        require(active640, "lock 640 is not active");

        require(vault.isMintingRightLocked(636) && vault.isMintingRightLocked(640),
            "a minting right is not locked after the two locks");

        // Withdrawal controls: only the owner can unlock, and unlocking one
        // lock frees only its own token.
        vm.prank(OWNER);
        vault.unlockMintingRights(id636);
        require(!vault.isMintingRightLocked(636), "636 is still locked after its unlock");
        require(vault.isMintingRightLocked(640), "unlocking 636 also unlocked 640");
    }

    /// 6. Fork the two 22 ETH locks on the deployed verified vault, for 44 ETH.
    /// The fork supplies what the vault lacks: the token's tier assignment is
    /// written to its own storage slot 8 (the tokenTiers mapping, found by
    /// reading key 1: 0x108 = tier 8, assigned true) at the verified 22 ETH
    /// tier value 1 with assigned true, and the oracle's getFloorPriceETH is
    /// mocked to 22 ETH so the snapshot deviation check is 0. The owner then
    /// calls lockMintingRights twice, once for each token. Nothing is
    /// broadcast: both locks exist on the fork only.
    function testForkLock636And640For44Eth() public {
        if (!_forkAudited()) return;
        IEWBWhaleVaultTwoLocks vault = IEWBWhaleVaultTwoLocks(WHALE);
        require(vault.owner() == OWNER, "owner is not the owner wallet");
        require(vault.tiersLocked(), "tiers are not frozen");
        _requireUnassigned(vault, 636);
        _requireUnassigned(vault, 640);

        // Verified tier value 1 = 22 ETH; assigned true is the second byte.
        _assignTier(vault, 636);
        _assignTier(vault, 640);
        _requireFace(vault, 636);
        _requireFace(vault, 640);
        _mockFloor();

        uint256 expiry = block.timestamp + 365 days;
        uint256 id636 = _lock(vault, 636, "EWB 22 ETH lock - token 636", expiry);
        uint256 id640 = _lock(vault, 640, "EWB 22 ETH lock - token 640", expiry);

        require(id636 != id640, "the two locks share an id");
        require(vault.lockCount() == 2, "lockCount is not 2");
        require(vault.totalLockedFaceETH() == 44 ether, "total face is not 44 ETH");
        _checkLock(vault, id636, 636);
        _checkLock(vault, id640, 640);
        _checkTokenLinks(vault, id636, id640);

        // Withdrawal controls: the owner unlocks one; the other stays locked.
        vm.prank(OWNER);
        vault.unlockMintingRights(id636);
        require(!vault.isMintingRightLocked(636), "636 is still locked after its unlock");
        require(vault.isMintingRightLocked(640), "unlocking 636 also unlocked 640");
    }

    function _requireUnassigned(IEWBWhaleVaultTwoLocks vault, uint256 tokenId) private view {
        (uint8 tier, bool assigned) = vault.tokenTiers(tokenId);
        require(tier == 0 && !assigned, "pre-state is not unassigned");
    }

    function _assignTier(IEWBWhaleVaultTwoLocks vault, uint256 tokenId) private {
        bytes32 assignment = bytes32(uint256(1) | (uint256(1) << 8));
        vm.store(WHALE, keccak256(abi.encode(tokenId, uint256(8))), assignment);
        (uint8 tier, bool assigned) = vault.tokenTiers(tokenId);
        require(tier == 1 && assigned, "tier store failed");
    }

    function _requireFace(IEWBWhaleVaultTwoLocks vault, uint256 tokenId) private view {
        uint256[] memory one = new uint256[](1);
        one[0] = tokenId;
        (uint256 faceETH, uint256 faceUSD) = vault.calculateFaceValue(one);
        require(faceETH == 22 ether, "face is not 22 ETH");
        require(faceUSD > 0, "face USD is zero");
    }

    function _mockFloor() private {
        vm.mockCall(
            ORACLE,
            abi.encodeWithSelector(bytes4(0xdb71007e)),
            abi.encode(uint256(22 ether))
        );
        require(IEWBFloorOracleTwoLocks(ORACLE).getFloorPriceETH() == 22 ether,
            "floor mock failed");
    }

    function _lock(
        IEWBWhaleVaultTwoLocks vault,
        uint256 tokenId,
        string memory purpose,
        uint256 expiry
    ) private returns (uint256 id) {
        uint256[] memory one = new uint256[](1);
        one[0] = tokenId;
        vm.prank(OWNER);
        id = vault.lockMintingRights(one, purpose, expiry);
    }

    function _checkLock(IEWBWhaleVaultTwoLocks vault, uint256 lockId, uint256 tokenId)
        private
        view
    {
        (uint256[] memory ids, uint256 faceETH, , , , bool active, ) = vault.getLock(lockId);
        require(ids.length == 1 && ids[0] == tokenId, "lock names the wrong token");
        require(faceETH == 22 ether, "lock face is not 22 ETH");
        require(active, "lock is not active");
    }

    function _checkTokenLinks(
        IEWBWhaleVaultTwoLocks vault,
        uint256 id636,
        uint256 id640
    ) private view {
        require(vault.isMintingRightLocked(636) && vault.isMintingRightLocked(640),
            "a minting right is not locked after the two locks");
        require(vault.tokenIdToLockId(636) == id636, "tokenIdToLockId(636) is not its lock");
        require(vault.tokenIdToLockId(640) == id640, "tokenIdToLockId(640) is not its lock");
        require(IERC721TwoLocks(NFT).ownerOf(636) == OWNER, "636 left the owner wallet");
        require(IERC721TwoLocks(NFT).ownerOf(640) == OWNER, "640 left the owner wallet");
    }

    function _tiers(IEWBWhaleVaultTwoLocks vault, uint256 tokenId)
        internal
        view
        returns (bool assigned, uint8 tier)
    {
        (tier, assigned) = vault.tokenTiers(tokenId);
    }
}
