// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBWhaleVaultFresh.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBBackingVerifier.sol";
import "../contracts/EWBTokenBoundAccount.sol";

interface VmRemediation {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function deal(address who, uint256 balance) external;
    function etch(address target, bytes calldata code) external;
    function expectRevert() external;
    function expectRevert(bytes4 selector) external;
    function expectRevert(bytes calldata data) external;
    function expectPartialRevert(bytes4 selector) external;
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
}

/// @dev The verified collection's mint interface, as published in
///      EWB-Lock-Adapter/docs/EWB-NFT-Contract-Source.txt.
interface IExposedWallsFresh {
    function owner() external view returns (address);
    function paused() external view returns (bool);
    function isPoolSet() external view returns (bool);
    function tokenPoolCount() external view returns (uint256);
    function tokenPrice() external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function mint(bytes32[] calldata proof, uint256 amount, uint256 clientNumber)
        external
        payable;
    function airdropUser(address user, uint256 amount, uint256 clientNumber) external;
    function setPaused(bool paused_) external;
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IERC20Fresh {
    function balanceOf(address account) external view returns (uint256);
}

interface IERC6551TokenFresh {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

// ── Mocks for the unit suite (no fork needed) ────────────────────────────

contract MockCollectionFresh {
    mapping(uint256 => address) private _owners;
    bool public failOwnerOf;

    function mintTo(address to, uint256 tokenId) external {
        _owners[tokenId] = to;
    }

    function setFailOwnerOf(bool fail) external {
        failOwnerOf = fail;
    }

    function ownerOf(uint256 tokenId) external view returns (address) {
        if (failOwnerOf) revert("ownerOf unavailable");
        address holder = _owners[tokenId];
        if (holder == address(0)) revert("nonexistent token");
        return holder;
    }
}

contract MockChainlinkFeed {
    uint8 public decimals = 8;
    uint80 private _roundId;
    int256 private _answer;
    uint256 private _startedAt;
    uint256 private _updatedAt;
    uint80 private _answeredInRound;

    constructor(uint8 decimals_, int256 answer_, uint256 updatedAt_) {
        _roundId = 1;
        _answer = answer_;
        _startedAt = updatedAt_;
        _updatedAt = updatedAt_;
        _answeredInRound = 1;
    }

    function description() external pure returns (string memory) {
        return "Mock ETH / USD";
    }

    function version() external pure returns (uint256) {
        return 4;
    }

    function set(int256 answer_, uint256 updatedAt_) external {
        _answer = answer_;
        _startedAt = updatedAt_;
        _updatedAt = updatedAt_;
    }

    function setRound(
        uint80 roundId_,
        int256 answer_,
        uint256 startedAt_,
        uint256 updatedAt_,
        uint80 answeredInRound_
    ) external {
        _roundId = roundId_;
        _answer = answer_;
        _startedAt = startedAt_;
        _updatedAt = updatedAt_;
        _answeredInRound = answeredInRound_;
    }

    function getRoundData(uint80)
        external
        view
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (_roundId, _answer, _startedAt, _updatedAt, _answeredInRound);
    }

    function latestRoundData()
        external
        view
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (_roundId, _answer, _startedAt, _updatedAt, _answeredInRound);
    }
}

/// @dev Mirrors the canonical ERC-6551 registry's account bytecode: an
///      ERC-1167 proxy (45 bytes) with the salt, chainId, tokenContract and
///      tokenId appended, so `EWBTokenBoundAccount.token()` reads the same
///      footer at offset 0x4d that the real registry appends.
contract MockRegistry6551 {
    function _initCode(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) private pure returns (bytes memory) {
        return abi.encodePacked(
            hex"3d60ad80600a3d3981f3",
            hex"363d3d373d3d3d363d73",
            implementation,
            hex"5af43d82803e903d91602b57fd5bf3",
            abi.encode(salt, chainId, tokenContract, tokenId)
        );
    }

    function _salt(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) private pure returns (bytes32) {
        return keccak256(abi.encode(implementation, salt, chainId, tokenContract, tokenId));
    }

    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) public view returns (address) {
        bytes32 hash = keccak256(_initCode(implementation, salt, chainId, tokenContract, tokenId));
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff),
                            address(this),
                            _salt(implementation, salt, chainId, tokenContract, tokenId),
                            hash
                        )
                    )
                )
            )
        );
    }

    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address addr) {
        addr = account(implementation, salt, chainId, tokenContract, tokenId);
        if (addr.code.length != 0) return addr;
        bytes memory init = _initCode(implementation, salt, chainId, tokenContract, tokenId);
        bytes32 derived = _salt(implementation, salt, chainId, tokenContract, tokenId);
        address created;
        assembly {
            created := create2(0, add(init, 0x20), mload(init), derived)
        }
        require(created == addr, "registry: create2 mismatch");
    }
}

contract MockWETHFresh {
    mapping(address => uint256) public balanceOf;

    function setBalance(address who, uint256 amount) external {
        balanceOf[who] = amount;
    }
}

contract MockCreditBridgeGuard {
    address public whaleVault;
    uint256 private _ltvBps = 3000;
    mapping(uint256 => uint256) private _deployed;
    bool private _failOnLock;
    bool private _failOnUnlock;
    bool private _failDeployedRead;
    bool private _failLtvRead;

    function setWhaleVault(address vault_) external {
        whaleVault = vault_;
    }

    function setDeployed(uint256 lockId, uint256 ethAmount) external {
        _deployed[lockId] = ethAmount;
    }

    function setLtvBps(uint256 bps) external {
        _ltvBps = bps;
    }

    function setFailures(bool onLock, bool onUnlock, bool deployedRead, bool ltvRead)
        external
    {
        _failOnLock = onLock;
        _failOnUnlock = onUnlock;
        _failDeployedRead = deployedRead;
        _failLtvRead = ltvRead;
    }

    function onLock(uint256, uint256) external {
        if (_failOnLock) revert("bridge onLock failed");
    }

    function onUnlock(uint256) external {
        if (_failOnUnlock) revert("bridge onUnlock failed");
    }

    function deployedForLock(uint256 lockId) external view returns (uint256) {
        if (_failDeployedRead) revert("deployed read failed");
        return _deployed[lockId];
    }

    function ltvBps() external view returns (uint256) {
        if (_failLtvRead) revert("ltv read failed");
        return _ltvBps;
    }
}

contract MockTwapSource {
    uint256 public twap;

    function set(uint256 twap_) external {
        twap = twap_;
    }

    function getTWAPFloorETH() external view returns (uint256) {
        return twap;
    }
}

contract BadBoundAccount {
    function token() external pure returns (uint256, address, uint256) {
        return (999, address(0xBAD), 7);
    }
}

// ── Unit suite: every rejection case and the three valid rights ──────────

contract ThreeRightsRemediationTest {
    VmRemediation private constant vm =
        VmRemediation(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant OTHER = address(0xB0B);

    uint256 private constant NOW = 1_800_000_000;
    uint256 private constant ETH_USD_ANSWER = 152131320601; // 1521.31320601, 8 decimals
    uint256 private constant ETH_USD_18 = 152131320601 * 1e10;
    uint256 private constant EXPIRY = NOW + 365 days;

    MockChainlinkFeed private feed;
    EWBFloorOracleFresh private oracle;
    EWBTokenBoundAccount private implementation;
    EWBWhaleVaultFresh private vault;
    MockCreditBridgeGuard private bridge;

    function setUp() public {
        vm.warp(NOW);
        feed = new MockChainlinkFeed(8, int256(ETH_USD_ANSWER), NOW);
        oracle = new EWBFloorOracleFresh(address(feed));
        implementation = new EWBTokenBoundAccount();
        vault = new EWBWhaleVaultFresh(address(oracle), address(implementation));

        MockCollectionFresh collectionMock = new MockCollectionFresh();
        vm.etch(COLLECTION, address(collectionMock).code);
        MockRegistry6551 registry = new MockRegistry6551();
        vm.etch(REGISTRY, address(registry).code);
        MockWETHFresh weth = new MockWETHFresh();
        vm.etch(WETH, address(weth).code);

        bridge = new MockCreditBridgeGuard();
        bridge.setWhaleVault(address(vault));

        _setTier(0, 315 ether);
        _setTier(1, 22 ether);
        _setTier(2, 10 ether);
        _setTier(3, 1 ether);

        vm.prank(OWNER);
        vault.setCreditBridge(address(bridge));
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    function _setTier(uint8 tier, uint256 floorETH) private {
        vm.prank(OWNER);
        oracle.setTierFloor(tier, floorETH);
    }

    function _mintToken(uint256 tokenId, address to) private {
        MockCollectionFresh(COLLECTION).mintTo(to, tokenId);
    }

    function _assign(uint256 tokenId, uint8 tier) private {
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = tokenId;
        tiers[0] = tier;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
    }

    function _mintAndAssign(uint256 tokenId, uint8 tier) private {
        _mintToken(tokenId, OWNER);
        _assign(tokenId, tier);
    }

    /// @dev Open the token's ERC-6551 account through the registry and give it
    ///      its own WETH balance, before the right is bound.
    function _openAndFund(uint256 tokenId, uint256 amount) private returns (address account) {
        account = IERC6551RegistryFresh(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, tokenId
        );
        require(account.code.length != 0, "mock account has no code");
        MockWETHFresh(WETH).setBalance(account, amount);
    }

    function _tierFace(uint8 tier) private pure returns (uint256) {
        if (tier == 0) return 315 ether;
        if (tier == 1) return 22 ether;
        if (tier == 2) return 10 ether;
        return 1 ether;
    }

    /// @dev A right ready to bind: minted to the admin, tiered, its account
    ///      opened and funded with its own WETH.
    function _prepare(uint256 tokenId, uint8 tier) private {
        _mintAndAssign(tokenId, tier);
        _openAndFund(tokenId, _tierFace(tier));
    }

    function _assignThree(uint256 a, uint256 b, uint256 c) private {
        uint256[] memory ids = new uint256[](3);
        uint8[] memory tiers = new uint8[](3);
        ids[0] = a;
        ids[1] = b;
        ids[2] = c;
        tiers[0] = 1;
        tiers[1] = 0;
        tiers[2] = 0;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
    }

    function _lockOne(uint256 tokenId, string memory purpose) private returns (uint256 id) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        vm.prank(OWNER);
        id = vault.lockMintingRights(ids, purpose, EXPIRY);
    }

    function _lockOneAt(uint256 tokenId, uint256 expiry) private returns (uint256 id) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        vm.prank(OWNER);
        id = vault.lockMintingRights(ids, "EWB fresh right", expiry);
    }

    // ── The three valid rights ──────────────────────────────────────────

    /// The agreed rights lock at 22 / 315 / 315 ETH against their own tier
    /// floors, each with its own ERC-6551 account bound to the token.
    function testThreeRightsLockWithPerTierFloors() public {
        uint256[3] memory tokenIds = [uint256(1001), 1002, 1003];
        _prepare(tokenIds[0], 1);
        _prepare(tokenIds[1], 0);
        _prepare(tokenIds[2], 0);

        uint256[3] memory expectedFace = [uint256(22 ether), 315 ether, 315 ether];
        address[3] memory accounts;
        for (uint256 i = 0; i < 3; i++) {
            uint256 lockId = _lockOne(tokenIds[i], "EWB fresh right");
            require(lockId == i + 1, "lock id");
            accounts[i] = _checkLockedRight(lockId, tokenIds[i], expectedFace[i]);
        }
        require(accounts[0] != accounts[1] && accounts[0] != accounts[2], "shared account");
        require(accounts[1] != accounts[2], "shared account");
        require(vault.totalLockedFaceETH() == 652 ether, "total face is not 652 ETH");
    }

    function _checkLockedRight(uint256 lockId, uint256 tokenId, uint256 expectedFace)
        private
        view
        returns (address account)
    {
        (uint256[] memory ids, uint256 faceETH, uint256 faceUSD,,, bool active,) =
            vault.getLock(lockId);
        require(ids.length == 1 && ids[0] == tokenId, "lock names the wrong token");
        require(faceETH == expectedFace, "face is not the agreed face");
        require(faceUSD == (expectedFace * ETH_USD_18) / 1e18, "face USD");
        require(active && !vault.lockLiquidated(lockId), "lock flags");
        require(vault.isMintingRightLocked(tokenId), "right not locked");
        require(vault.tokenIdToLockId(tokenId) == lockId, "token lock link");
        account = vault.tokenAccount(tokenId);
        require(account != address(0) && account.code.length != 0, "account has no code");
        require(vault.lockAccount(lockId) == account, "lock account");
        (uint256 chainId, address tokenContract, uint256 boundId) =
            IERC6551TokenFresh(account).token();
        require(chainId == 1, "account chain");
        require(tokenContract == COLLECTION, "account contract");
        require(boundId == tokenId, "account token id");
    }

    /// One floor cannot fit both rights: at the live 4.29 ETH floor the 22 ETH
    /// and 315 ETH rights each fail the unchanged ±5% rule; per-tier floors
    /// pass. A single batch floor of 217.33 ETH is not needed at all.
    function testOneFloorCannotPriceBothTiers() public {
        _prepare(1010, 1);
        _prepare(1011, 0);

        _setTier(1, 4.29 ether);
        _setTier(0, 4.29 ether);
        vm.expectPartialRevert(EWBWhaleVaultFresh.PriceDeviation.selector);
        _lockOne(1010, "22 ETH right at 4.29 ETH floor");
        vm.expectPartialRevert(EWBWhaleVaultFresh.PriceDeviation.selector);
        _lockOne(1011, "315 ETH right at 4.29 ETH floor");

        _setTier(1, 22 ether);
        _setTier(0, 315 ether);
        require(_lockOne(1010, "22 ETH right at its tier floor") == 1, "22 ETH right");
        require(_lockOne(1011, "315 ETH right at its tier floor") == 2, "315 ETH right");
        require(vault.totalLockedFaceETH() == 337 ether, "total face");
    }

    /// The ±5% rule keeps the audit's ranges: 22 ETH accepts 20.9–23.1 ETH and
    /// 315 ETH accepts 299.25–330.75 ETH, each boundary face-relative.
    function testDeviationBoundaries() public {
        _prepare(1020, 1);
        _prepare(1021, 0);

        _setTier(1, 20.9 ether);
        require(_lockOne(1020, "22 ETH at 20.9 floor") == 1, "20.9 floor rejected");
        _prepare(1022, 1);
        _setTier(1, 23.1 ether);
        require(_lockOne(1022, "22 ETH at 23.1 floor") == 2, "23.1 floor rejected");

        _mintAndAssign(1023, 1);
        _setTier(1, 23.11 ether);
        vm.expectPartialRevert(EWBWhaleVaultFresh.PriceDeviation.selector);
        _lockOne(1023, "22 ETH at 23.11 floor");

        _setTier(0, 299.25 ether);
        require(_lockOne(1021, "315 ETH at 299.25 floor") == 3, "299.25 floor rejected");

        _prepare(1024, 0);
        _setTier(0, 330.75 ether);
        require(_lockOne(1024, "315 ETH at 330.75 floor") == 4, "330.75 floor rejected");

        _mintAndAssign(1025, 0);
        _setTier(0, 330.76 ether);
        vm.expectPartialRevert(EWBWhaleVaultFresh.PriceDeviation.selector);
        _lockOne(1025, "315 ETH at 330.76 floor");

        _mintAndAssign(1026, 0);
        _setTier(0, 299.24 ether);
        vm.expectPartialRevert(EWBWhaleVaultFresh.PriceDeviation.selector);
        _lockOne(1026, "315 ETH at 299.24 floor");
    }

    // ── Oracle: missing, stale and zero are Unavailable ─────────────────

    function testMissingStaleAndZeroFloorRevertsUnavailable() public {
        // Missing floor: a fresh oracle with no tier floors set.
        EWBFloorOracleFresh bareOracle = new EWBFloorOracleFresh(address(feed));
        EWBWhaleVaultFresh bareVault =
            new EWBWhaleVaultFresh(address(bareOracle), address(implementation));
        _mintToken(1030, OWNER);
        uint256[] memory ids = new uint256[](1);
        ids[0] = 1030;
        uint8[] memory tiers = new uint8[](1);
        tiers[0] = 1;
        vm.prank(OWNER);
        bareVault.setTokenTiers(ids, tiers);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        vm.prank(OWNER);
        bareVault.lockMintingRights(ids, "unset floor", EXPIRY);

        // Stale floor: one second beyond manualFloorMaxAge.
        _mintAndAssign(1031, 1);
        vm.warp(NOW + oracle.manualFloorMaxAge() + 1);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1031, "stale floor");
    }

    function testStaleOrZeroEthUsdRevertsUnavailable() public {
        _mintAndAssign(1032, 1);

        feed.set(int256(ETH_USD_ANSWER), NOW - 3601);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1032, "stale eth/usd");

        feed.set(0, NOW);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1032, "zero eth/usd");

        feed.set(-1, NOW);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1032, "negative eth/usd");
    }

    function testNoTwapCapAndTwapDeviation() public {
        _prepare(1033, 0);

        // The live 50 ETH no-TWAP cap would block the 315 ETH floor. The
        // fresh cap is 500 ETH by default; a floor above it is refused.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBFloorOracleFresh.AboveNoTwapCap.selector);
        oracle.setTierFloor(0, 501 ether);

        vm.prank(OWNER);
        oracle.setMaxManualFloorNoTwap(600 ether);
        _setTier(0, 315 ether);

        // A floor of zero or an unknown tier is refused at set time.
        vm.prank(OWNER);
        vm.expectRevert(EWBFloorOracleFresh.InvalidFloor.selector);
        oracle.setTierFloor(0, 0);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBFloorOracleFresh.InvalidTier.selector);
        oracle.setTierFloor(4, 315 ether);

        // With a TWAP source the floor must be within ±5% of the TWAP, and a
        // TWAP read of zero refuses the floor.
        MockTwapSource twap = new MockTwapSource();
        vm.prank(OWNER);
        oracle.setTwapSource(address(twap));
        twap.set(0);
        vm.prank(OWNER);
        vm.expectRevert(EWBFloorOracleFresh.TwapUnavailable.selector);
        oracle.setTierFloor(0, 315 ether);

        twap.set(300 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether); // exactly 5% above 300: passes
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBFloorOracleFresh.TwapDeviation.selector);
        oracle.setTierFloor(0, 316 ether);

        require(_lockOne(1033, "315 ETH with 5% TWAP cross-check") == 1, "lock with twap");
    }

    function testChainlinkRoundValidation() public {
        _prepare(1330, 1);

        // answeredInRound < roundId: the answer was not carried in this round.
        feed.setRound(10, int256(ETH_USD_ANSWER), NOW, NOW, 9);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1330, "stale round");

        // Incomplete round: updatedAt or startedAt is zero.
        feed.setRound(10, int256(ETH_USD_ANSWER), NOW, 0, 10);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1330, "round not complete");
        feed.setRound(10, int256(ETH_USD_ANSWER), 0, NOW, 10);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1330, "round not started");

        // Round id zero is not a Chainlink round.
        feed.setRound(0, int256(ETH_USD_ANSWER), NOW, NOW, 0);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1330, "zero round");

        // A round updated in the future.
        feed.setRound(10, int256(ETH_USD_ANSWER), NOW + 1, NOW + 1, 10);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        _lockOne(1330, "future round");

        // A complete, current round passes.
        feed.setRound(10, int256(ETH_USD_ANSWER), NOW, NOW, 10);
        require(_lockOne(1330, "valid round") == 1, "valid round refused");
    }

    function testOracleIsOwnerOnly() public {
        vm.prank(OTHER);
        vm.expectRevert(EWBFloorOracleFresh.NotOwner.selector);
        oracle.setTierFloor(0, 315 ether);
    }

    // ── Duplicate IDs, exclusion and tiers ──────────────────────────────

    function testDuplicateTokenIdsAreRejected() public {
        _prepare(1040, 0);

        uint256[] memory ids = new uint256[](2);
        ids[0] = 1040;
        ids[1] = 1040;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.DuplicateTokenId.selector);
        vault.lockMintingRights(ids, "duplicate in one call", EXPIRY);

        uint8[] memory tiers = new uint8[](2);
        tiers[0] = 0;
        tiers[1] = 0;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.DuplicateTokenId.selector);
        vault.setTokenTiers(ids, tiers);

        _lockOne(1040, "first lock");
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenIdAlreadyLocked.selector);
        _lockOne(1040, "second lock of the same token");
    }

    function testTokenIds636And640AreExcluded() public {
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        tiers[0] = 1;

        ids[0] = 636;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        vault.setTokenTiers(ids, tiers);
        ids[0] = 640;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        vault.setTokenTiers(ids, tiers);

        _mintToken(636, OWNER);
        _mintToken(640, OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        _lockOne(636, "excluded 636");
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        _lockOne(640, "excluded 640");

        uint256[] memory excluded = new uint256[](1);
        excluded[0] = 636;
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        vault.calculateFaceValue(excluded);
    }

    function testInvalidTierIsRejected() public {
        _mintToken(1050, OWNER);
        uint256[] memory ids = new uint256[](1);
        ids[0] = 1050;
        uint8[] memory tiers = new uint8[](1);
        tiers[0] = 4;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.InvalidTier.selector);
        vault.setTokenTiers(ids, tiers);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.InvalidTierParam.selector);
        vault.reserveRight(4, "bad tier", EXPIRY);

        // The agreed numbering is SUPER_RARE = 1 (22 ETH), EPIC = 0 (315 ETH).
        _assignThree(1051, 1052, 1053);
        _mintToken(1051, OWNER);
        _mintToken(1052, OWNER);
        _mintToken(1053, OWNER);
        uint256[] memory three = new uint256[](3);
        three[0] = 1051;
        three[1] = 1052;
        three[2] = 1053;
        (uint256 faceETH,) = vault.calculateFaceValue(three);
        require(faceETH == 652 ether, "tiers [1,0,0] must price 22/315/315");
    }

    function testTokenMustBeMintedTieredAndOwnedByAdmin() public {
        uint256[] memory ids = new uint256[](1);

        // Unminted token with a tier assigned: ownerOf reverts, so no guessed
        // or non-existent ID is recorded.
        _assign(1060, 1);
        ids[0] = 1060;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenNotMinted.selector);
        vault.lockMintingRights(ids, "unminted", EXPIRY);

        // Minted but untiered.
        _mintToken(1061, OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TierNotAssigned.selector);
        _lockOne(1061, "untiered");

        // Tiered but held by a third party.
        _mintToken(1062, OTHER);
        _assign(1062, 1);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenNotOwnedByVaultOwner.selector);
        _lockOne(1062, "third-party token");

        // ownerOf unavailable is not zero and not accepted.
        _mintAndAssign(1063, 1);
        MockCollectionFresh(COLLECTION).setFailOwnerOf(true);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenNotMinted.selector);
        _lockOne(1063, "ownerOf unavailable");
        MockCollectionFresh(COLLECTION).setFailOwnerOf(false);
    }

    function testPurposeAndExpiry() public {
        _prepare(1070, 1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1070;
        vm.prank(OWNER);
        vm.expectRevert(EWBWhaleVaultFresh.EmptyPurpose.selector);
        vault.lockMintingRights(ids, "", EXPIRY);

        vm.prank(OWNER);
        vm.expectRevert(EWBWhaleVaultFresh.ExpiryInPast.selector);
        vault.lockMintingRights(ids, "past expiry", NOW - 1);

        vm.prank(OWNER);
        vm.expectRevert(EWBWhaleVaultFresh.ExpiryInPast.selector);
        vault.lockMintingRights(ids, "expiry at now", NOW);

        // expiresAt == 0 is recorded as an indefinite lock, not silently lost.
        uint256 indefinite = _lockOneAt(1070, 0);
        (, , , , uint256 expiresAt,,) = vault.getLock(indefinite);
        require(expiresAt == 0, "indefinite expiry not recorded");
    }

    function testLocksAreOwnerOnlyAndPauseBlocksNewOnes() public {
        _prepare(1075, 1);
        uint256[] memory ids = new uint256[](1);
        ids[0] = 1075;

        vm.prank(OTHER);
        vm.expectRevert(EWBWhaleVaultFresh.NotOwner.selector);
        vault.lockMintingRights(ids, "not owner", EXPIRY);

        vm.prank(OTHER);
        vm.expectRevert(EWBWhaleVaultFresh.NotOwner.selector);
        vault.pause();

        vm.prank(OWNER);
        vault.pause();
        vm.prank(OWNER);
        vm.expectRevert(EWBWhaleVaultFresh.ContractPaused.selector);
        vault.lockMintingRights(ids, "paused", EXPIRY);
        vm.prank(OWNER);
        vm.expectRevert(EWBWhaleVaultFresh.ContractPaused.selector);
        vault.reserveRight(1, "paused", EXPIRY);

        vm.prank(OWNER);
        vault.unpause();
        require(_lockOne(1075, "after unpause") == 1, "lock after unpause");
    }

    function testBatchAndTotalLimits() public {
        // A batch of three EPIC rights is 945 ETH, above the 700 ETH per-lock
        // maximum.
        uint256[] memory three = new uint256[](3);
        for (uint256 i = 0; i < 3; i++) {
            uint256 id = 1080 + i;
            _mintAndAssign(id, 0);
            three[i] = id;
        }
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.AboveLockMax.selector);
        vault.lockMintingRights(three, "above per-lock max", EXPIRY);

        // The agreed [22, 315, 315] batch is 652 ETH: within the per-lock max
        // and within the total limit, priced per tier, each right backed by its
        // own account's WETH.
        uint256[] memory batch = new uint256[](3);
        for (uint256 i = 0; i < 3; i++) {
            batch[i] = 1090 + i;
        }
        _prepare(batch[0], 1);
        _prepare(batch[1], 0);
        _prepare(batch[2], 0);
        vm.prank(OWNER);
        uint256 batchId = vault.lockMintingRights(batch, "the three agreed rights", EXPIRY);
        require(batchId == 1, "batch lock id");
        (, uint256 faceETH,,,,,) = vault.getLock(batchId);
        require(faceETH == 652 ether, "batch face is not 652 ETH");
        require(vault.totalLockedFaceETH() == 652 ether, "total after batch");

        // The total limit is 6,391 ETH: nine 2x315 locks add 5,670 (6,322 in
        // total); a tenth would add 630 and reach 6,952 and is refused.
        uint256 nextToken = 2000;
        for (uint256 round = 0; round < 10; round++) {
            uint256[] memory pair = new uint256[](2);
            for (uint256 k = 0; k < 2; k++) {
                _prepare(nextToken, 0);
                pair[k] = nextToken;
                nextToken++;
            }
            if (round == 9) {
                vm.prank(OWNER);
                vm.expectPartialRevert(EWBWhaleVaultFresh.TotalCreditExceeded.selector);
                vault.lockMintingRights(pair, "past total credit", EXPIRY);
            } else {
                vm.prank(OWNER);
                vault.lockMintingRights(pair, "630 ETH lock", EXPIRY);
            }
        }
        require(vault.totalLockedFaceETH() == 6322 ether, "total credit arithmetic");
    }

    // ── Reserve before mint, bind to the actual minted ID ───────────────

    function testReserveBeforeMintThenBindActualId() public {
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(1, "EWB 22 ETH right reserved", EXPIRY);
        (, uint256 faceETH,,, uint256 expiresAt, bool active, string memory purpose) =
            vault.getLock(lockId);
        require(faceETH == 22 ether && active, "reserved face");
        require(expiresAt == EXPIRY, "reserved expiry");
        require(
            keccak256(bytes(purpose)) == keccak256(bytes("EWB 22 ETH right reserved")),
            "reserved purpose"
        );
        require(!vault.lockBound(lockId), "must not be bound before mint");
        require(vault.lockAccount(lockId) == address(0), "account before bind");
        require(vault.totalLockedFaceETH() == 22 ether, "reserved face counted");
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotBound.selector);
        vault.liquidateLock(lockId);

        // The token is minted after the reservation and its account funded;
        // the guess is never booked.
        _mintAndAssign(1100, 1);
        _openAndFund(1100, 22 ether);
        vm.prank(OWNER);
        vault.bindRight(lockId, 1100);

        (uint256[] memory ids,,,,,,) = vault.getLock(lockId);
        require(ids.length == 1 && ids[0] == 1100, "bound token id");
        require(vault.lockBound(lockId), "bound flag");
        address account = vault.tokenAccount(1100);
        require(account.code.length != 0 && vault.lockAccount(lockId) == account, "bound account");
        require(vault.tokenIdToLockId(1100) == lockId, "bound lock link");
        require(vault.totalLockedFaceETH() == 22 ether, "total after bind");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockAlreadyBound.selector);
        vault.bindRight(lockId, 1101);
    }

    function testBindRejectsWrongTierAndNeedsFreshFloor() public {
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(1, "22 ETH right", EXPIRY);

        _mintAndAssign(1110, 0); // EPIC token for a SUPER_RARE reservation
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TierMismatch.selector);
        vault.bindRight(lockId, 1110);

        // A stale floor refuses the binding at the actual minted ID.
        vm.warp(NOW + oracle.manualFloorMaxAge() + 1);
        _mintAndAssign(1111, 1);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        vm.prank(OWNER);
        vault.bindRight(lockId, 1111);
    }

    function testBindRejectsForeignMintedAndAlreadyBoundToken() public {
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(1, "22 ETH right", EXPIRY);

        // A token minted to another address cannot be bound to the admin's
        // reservation, even with the right tier: the vault reads ownerOf.
        _mintAndAssign(1125, 1);
        MockCollectionFresh(COLLECTION).mintTo(OTHER, 1125);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenNotOwnedByVaultOwner.selector);
        vault.bindRight(lockId, 1125);

        // An unminted ID is refused.
        _assign(1126, 1);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenNotMinted.selector);
        vault.bindRight(lockId, 1126);

        // 640 is excluded even when the admin holds it.
        _mintToken(640, OWNER);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        vault.bindRight(lockId, 640);

        // Bind the actual admin-held token, backed by its own account's WETH;
        // a second reservation cannot bind the same token id.
        _mintToken(1127, OWNER);
        _assign(1127, 1);
        _openAndFund(1127, 22 ether);
        vm.prank(OWNER);
        vault.bindRight(lockId, 1127);

        vm.prank(OWNER);
        uint256 second = vault.reserveRight(1, "second 22 ETH right", EXPIRY);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.TokenIdAlreadyLocked.selector);
        vault.bindRight(second, 1127);
    }

    // ── Credit bridge wiring and debt guards ────────────────────────────

    function testCreditBridgeIsVerifiedAndSetOnce() public {
        EWBWhaleVaultFresh fresh = new EWBWhaleVaultFresh(address(oracle), address(implementation));

        vm.prank(OTHER);
        vm.expectRevert(EWBWhaleVaultFresh.NotOwner.selector);
        fresh.setCreditBridge(address(bridge));

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeNotContract.selector);
        fresh.setCreditBridge(address(0xBEEF));

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeVaultMismatch.selector);
        fresh.setCreditBridge(address(bridge)); // points at `vault`, not `fresh`

        MockCreditBridgeGuard right = new MockCreditBridgeGuard();
        right.setWhaleVault(address(fresh));
        vm.prank(OWNER);
        fresh.setCreditBridge(address(right));
        require(fresh.creditBridge() == address(right), "bridge not set");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeAlreadySet.selector);
        fresh.setCreditBridge(address(right));
    }

    function testUnlockRefusedWhileDebtOutstanding() public {
        _prepare(1120, 1);
        uint256 lockId = _lockOne(1120, "22 ETH right");

        // Maturity is reached, but secured debt still blocks release.
        vm.warp(EXPIRY);
        bridge.setDeployed(lockId, 5 ether);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.DebtOutstanding.selector);
        vault.unlockMintingRights(lockId);

        // Liquidation is allowed while debt stands, but the token stays locked.
        vm.prank(OWNER);
        vault.liquidateLock(lockId);
        require(vault.lockLiquidated(lockId), "not liquidated");

        bridge.setDeployed(lockId, 0);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(!vault.isMintingRightLocked(1120), "token still locked");
        require(vault.lockLiquidated(lockId), "liquidation flag kept");
        require(vault.totalLockedFaceETH() == 0, "total after unlock");
        require(
            vault.liquidationRecipient(lockId) == vault.tokenAccount(1120),
            "liquidation recipient is not the account"
        );

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotActive.selector);
        vault.unlockMintingRights(lockId);
    }

    function testUnlockEnforcesRecordedExpiry() public {
        _prepare(1121, 1);
        uint256 lockId = _lockOne(1121, "22 ETH right");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotExpired.selector);
        vault.unlockMintingRights(lockId);

        vm.warp(EXPIRY - 1);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotExpired.selector);
        vault.unlockMintingRights(lockId);
        require(vault.isMintingRightLocked(1121), "premature unlock changed state");

        vm.warp(EXPIRY);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(!vault.isMintingRightLocked(1121), "token still locked at expiry");
        require(vault.totalLockedFaceETH() == 0, "face not released at expiry");
    }

    function testZeroExpiryLockNeverElapses() public {
        _prepare(1122, 1);
        uint256 lockId = _lockOneAt(1122, 0);

        vm.warp(NOW + 800 days);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotExpired.selector);
        vault.unlockMintingRights(lockId);
        require(vault.isMintingRightLocked(1122), "indefinite lock unlocked");
    }

    function testUnlockRejectsUnauthorizedCallerAfterExpiry() public {
        _prepare(1123, 1);
        uint256 lockId = _lockOne(1123, "22 ETH right");
        vm.warp(EXPIRY);

        vm.prank(OTHER);
        vm.expectRevert(EWBWhaleVaultFresh.NotOwner.selector);
        vault.unlockMintingRights(lockId);
        require(vault.isMintingRightLocked(1123), "unauthorized unlock changed state");
    }

    function testMaturityDoesNotReleaseWhileSecuredDebtStands() public {
        _prepare(1124, 1);
        uint256 lockId = _lockOne(1124, "22 ETH right");
        bridge.setDeployed(lockId, 5 ether);

        vm.warp(EXPIRY);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.DebtOutstanding.selector);
        vault.unlockMintingRights(lockId);
        require(vault.isMintingRightLocked(1124), "maturity unlocked a debt-backed right");

        bridge.setDeployed(lockId, 0);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(!vault.isMintingRightLocked(1124), "debt-cleared right remained locked");
    }

    function testFrozenRights636And640RemainExcluded() public {
        uint256[] memory ids = new uint256[](2);
        ids[0] = 636;
        ids[1] = 640;
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        vault.lockMintingRights(ids, "frozen ids", EXPIRY);
        vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
        vault.calculateFaceValue(ids);
        require(vault.lockCount() == 0 && vault.totalLockedFaceETH() == 0, "frozen ids changed state");
    }

    function testBridgeFailuresAreSurfacedNotSwallowed() public {
        _prepare(1130, 1);

        bridge.setFailures(true, false, false, false);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeCallFailed.selector);
        _lockOne(1130, "onLock failure");

        bridge.setFailures(false, true, false, false);
        uint256 lockId = _lockOne(1130, "onLock ok, onUnlock failure");
        vm.warp(EXPIRY);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeCallFailed.selector);
        vault.unlockMintingRights(lockId);

        bridge.setFailures(false, false, true, true);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeUnavailable.selector);
        vault.unlockMintingRights(lockId);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeUnavailable.selector);
        vault.liquidateLock(lockId);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.CreditBridgeUnavailable.selector);
        vault.revalueLock(lockId, 22 ether);
    }

    function testRevalueRefusedBelowBridgeRequirement() public {
        _prepare(1140, 0);
        uint256 lockId = _lockOne(1140, "315 ETH right");

        // 30 ETH deployed at the bridge's 3,000 bps LTV requires 100 ETH face.
        bridge.setDeployed(lockId, 30 ether);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.FaceBelowBridgeRequirement.selector);
        vault.revalueLock(lockId, 90 ether);

        vm.prank(OWNER);
        vault.revalueLock(lockId, 100 ether);
        (, uint256 faceETH, uint256 faceUSD,,,,) = vault.getLock(lockId);
        require(faceETH == 100 ether, "revalued face");
        require(faceUSD == (100 ether * ETH_USD_18) / 1e18, "revalued usd");
        require(vault.totalLockedFaceETH() == 100 ether, "total after revalue");

        vm.prank(OWNER);
        vm.expectRevert(EWBWhaleVaultFresh.ZeroFace.selector);
        vault.revalueLock(lockId, 0);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.AboveLockMax.selector);
        vault.revalueLock(lockId, 701 ether);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotFound.selector);
        vault.revalueLock(99, 100 ether);
    }

    function testLiquidationRequiresExpiryOrDebtAndHoldsInAccount() public {
        _prepare(1150, 1);
        uint256 lockId = _lockOneAt(1150, NOW + 10);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockNotExpired.selector);
        vault.liquidateLock(lockId);

        vm.warp(NOW + 10);
        vm.prank(OWNER);
        vault.liquidateLock(lockId);
        require(vault.lockLiquidated(lockId), "not liquidated");
        require(vault.liquidationRecipient(lockId) == vault.tokenAccount(1150),
            "liquidation not held for the ERC-6551 account");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.AlreadyLiquidated.selector);
        vault.liquidateLock(lockId);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.LockIsLiquidated.selector);
        vault.revalueLock(lockId, 22 ether);
    }

    // ── ERC-6551 account checks ─────────────────────────────────────────

    function testAccountMustExistAndBeBound() public {
        // An implementation with no code cannot open accounts.
        vm.expectPartialRevert(EWBWhaleVaultFresh.AccountImplementationNotDeployed.selector);
        new EWBWhaleVaultFresh(address(oracle), address(0xDEAD));

        vm.expectRevert(EWBWhaleVaultFresh.InvalidAddress.selector);
        new EWBWhaleVaultFresh(address(0), address(implementation));

        // A wrong account implementation whose token() does not bind.
        BadBoundAccount bad = new BadBoundAccount();
        EWBWhaleVaultFresh badVault =
            new EWBWhaleVaultFresh(address(oracle), address(bad));
        _mintToken(1160, OWNER);
        uint256[] memory ids = new uint256[](1);
        ids[0] = 1160;
        uint8[] memory tiers = new uint8[](1);
        tiers[0] = 1;
        vm.prank(OWNER);
        badVault.setTokenTiers(ids, tiers);
        IERC6551RegistryFresh(REGISTRY).createAccount(
            address(bad), bytes32(0), 1, COLLECTION, 1160
        );
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.AccountNotBound.selector);
        badVault.lockMintingRights(ids, "bad binding", EXPIRY);
    }

    function testVaultRequiresTheDeployedAccount() public {
        // The vault requires the account to exist; it does not create it.
        _mintAndAssign(1170, 1);
        vm.expectPartialRevert(EWBWhaleVaultFresh.AccountNotDeployed.selector);
        _lockOne(1170, "no account");

        // With registry code removed, the account lookup returns nothing and
        // the lock is refused rather than recorded without an account.
        _openAndFund(1170, 22 ether);
        vm.etch(REGISTRY, hex"00");
        vm.expectRevert();
        _lockOne(1170, "no registry");

        // Restore for the rest of the suite.
        MockRegistry6551 registry = new MockRegistry6551();
        vm.etch(REGISTRY, address(registry).code);
        require(_lockOne(1170, "registry back") == 1, "lock after registry restore");
    }

    // ── Backing verifier ────────────────────────────────────────────────

    function testBackingIsReadPerAccountAndNotDeployedIsNotZero() public {
        EWBBackingVerifier verifier = new EWBBackingVerifier(address(implementation));
        address predicted = IERC6551RegistryFresh(REGISTRY).account(
            address(implementation), bytes32(0), 1, COLLECTION, 1001
        );
        // WETH at the predicted address, no code yet: never counted.
        MockWETHFresh(WETH).setBalance(predicted, 22 ether);
        EWBBackingVerifier.RightRead memory before = verifier.readRight(1001, 22 ether);
        require(
            keccak256(bytes(before.status)) == keccak256(bytes("Not deployed")),
            "status before deploy"
        );
        require(!before.confirmed, "confirmed before deploy");
        require(before.account == predicted, "predicted account");

        // The account exists and holds its own 22 WETH; the lock is recorded
        // with the backing already in place.
        _prepare(1001, 1);
        _lockOne(1001, "22 ETH right");

        EWBBackingVerifier.RightRead memory backed = verifier.readRight(1001, 22 ether);
        require(
            keccak256(bytes(backed.status)) == keccak256(bytes("Backed")), "status backed"
        );
        require(backed.confirmed && backed.bound, "confirmed after lock");
        require(backed.accountDeployed && backed.account == predicted, "account after lock");
        require(backed.wethBalance == 22 ether, "weth balance");

        // Wrong amount and zero balance are distinguished.
        EWBBackingVerifier.RightRead memory wrong = verifier.readRight(1001, 315 ether);
        require(keccak256(bytes(wrong.status)) == keccak256(bytes("Mismatch")), "mismatch");
        require(!wrong.confirmed, "mismatch confirmed");
        MockWETHFresh(WETH).setBalance(predicted, 0);
        EWBBackingVerifier.RightRead memory none = verifier.readRight(1001, 22 ether);
        require(keccak256(bytes(none.status)) == keccak256(bytes("No backing")), "no backing");
        require(!none.confirmed, "no backing confirmed");

        // No implementation code: "Not deployed" again.
        EWBBackingVerifier undeployed = new EWBBackingVerifier(address(0xDEAD));
        EWBBackingVerifier.RightRead memory missing = undeployed.readRight(1001, 22 ether);
        require(
            keccak256(bytes(missing.status)) == keccak256(bytes("Not deployed")),
            "undeployed implementation"
        );
        require(!missing.confirmed, "undeployed confirmed");
    }

    function testThreeRightBackingIsSummedOnlyWhenAllConfirmed() public {
        uint256[3] memory ids = [uint256(1201), 1202, 1203];
        _prepare(ids[0], 1);
        _prepare(ids[1], 0);
        _prepare(ids[2], 0);
        uint256[3] memory amounts = [uint256(22 ether), 315 ether, 315 ether];

        EWBBackingVerifier verifier = new EWBBackingVerifier(address(implementation));
        for (uint256 i = 0; i < 3; i++) {
            _lockOne(ids[i], "EWB fresh right");
            MockWETHFresh(WETH).setBalance(vault.tokenAccount(ids[i]), amounts[i]);
        }

        (
            EWBBackingVerifier.RightRead[3] memory reads,
            bool allConfirmed,
            uint256 confirmedTotal,
            uint256 targetTotal
        ) = verifier.readThree(ids);
        require(allConfirmed, "all three not confirmed");
        require(confirmedTotal == 652 ether && targetTotal == 652 ether, "652 total");
        for (uint256 i = 0; i < 3; i++) {
            require(reads[i].confirmed, "right not confirmed");
            require(reads[i].wethBalance == amounts[i], "right balance");
        }

        // One right short: the total counts only confirmed accounts.
        MockWETHFresh(WETH).setBalance(vault.tokenAccount(ids[1]), 314 ether);
        (, allConfirmed, confirmedTotal,) = verifier.readThree(ids);
        require(!allConfirmed, "short right still confirmed");
        require(confirmedTotal == 337 ether, "confirmed total with one short");

        // Duplicate token IDs are rejected rather than counted twice.
        uint256[3] memory dup = [uint256(1201), 1201, 1203];
        vm.expectPartialRevert(EWBBackingVerifier.DuplicateTokenId.selector);
        verifier.readThree(dup);
    }

    function testBindingRequiresEachRightsOwnWeth() public {
        vm.prank(OWNER);
        uint256 right1 = vault.reserveRight(1, "22 ETH right", EXPIRY);
        vm.prank(OWNER);
        uint256 right2 = vault.reserveRight(0, "315 ETH right", EXPIRY);

        _mintAndAssign(1301, 1);
        _mintAndAssign(1302, 0);
        // Right 2's account holds 630 WETH; right 1's account exists with no
        // WETH: another right's balance does not back right 1.
        address acc2 = _openAndFund(1302, 630 ether);
        require(acc2.code.length != 0, "account");
        _openAndFund(1301, 0);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.BackingShort.selector);
        vault.bindRight(right1, 1301);

        // Its own account holds 21 WETH: short of 22.
        _openAndFund(1301, 21 ether);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.BackingShort.selector);
        vault.bindRight(right1, 1301);

        // Its own account holds exactly 22 WETH: binds. Right 2 binds on its
        // own 630 WETH in its own account.
        _openAndFund(1301, 22 ether);
        vm.prank(OWNER);
        vault.bindRight(right1, 1301);
        vm.prank(OWNER);
        vault.bindRight(right2, 1302);
        require(vault.lockBound(right1) && vault.lockBound(right2), "binding");
        require(vault.totalLockedFaceETH() == 337 ether, "total after binding");
        require(
            vault.tokenAccount(1301) != vault.tokenAccount(1302), "shared backing account"
        );

        // A direct lock also requires the right's own WETH before it records.
        _mintAndAssign(1303, 0);
        _openAndFund(1303, 314 ether);
        vm.expectPartialRevert(EWBWhaleVaultFresh.BackingShort.selector);
        _lockOne(1303, "314 WETH backing");
        _openAndFund(1303, 315 ether);
        require(_lockOne(1303, "315 WETH backing") == 3, "lock after funding");
    }

    function testOwnerIsTheAgreedAdministrator() public {
        require(vault.owner() == OWNER, "vault owner is not the administrator");
        require(vault.owner() == 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf, "agreed admin");
        require(vault.oracle() == address(oracle), "immutable oracle");
        require(vault.accountImplementation() == address(implementation), "immutable implementation");
    }
}

// ── Mainnet-fork suite: the real collection, registry and WETH ──────────

interface ILiveOracleETHUSDFresh {
    function ETH_USD_FEED() external view returns (address);
    function getETHUSDPrice() external view returns (uint256);
}

contract ThreeRightsForkRemediationTest {
    VmRemediation private constant vm =
        VmRemediation(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant LIVE_ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;

    uint256 private constant ETH_USD_ANSWER = 152131320601;
    bytes32 private constant MINT_TOPIC = keccak256("Mint(uint256)");

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function _lastMintId() private returns (uint256 id) {
        VmRemediation.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i = 0; i < logs.length; i++) {
            if (
                logs[i].emitter == COLLECTION && logs[i].topics.length > 1
                    && logs[i].topics[0] == MINT_TOPIC
            ) {
                id = uint256(logs[i].topics[1]);
            }
        }
    }

    function _openMinting(IExposedWallsFresh collection) private {
        if (collection.paused()) {
            vm.prank(collection.owner());
            collection.setPaused(false);
        }
    }

    /// @dev This test contract receives tokens it mints itself.
    function onERC721Received(address, address, uint256, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return 0x150b7a02;
    }

    function _mintOne(
        IExposedWallsFresh collection,
        address minter,
        uint256 price,
        uint256 clientNumber
    ) private returns (uint256 id) {
        vm.deal(minter, minter.balance + price);
        vm.recordLogs();
        vm.prank(minter);
        collection.mint{value: price}(new bytes32[](0), 1, clientNumber);
        id = _lastMintId();
        require(id != 0, "no Mint event");
        require(collection.ownerOf(id) == minter, "minted to the wrong owner");
    }

    /// The collection does not read the vault: it mints while unpaused to any
    /// caller, refuses mint while paused, and its airdrops are owner-only.
    function testForkCollectionMintAndPausedBehaviour() public {
        if (!_fork()) return;
        IExposedWallsFresh collection = IExposedWallsFresh(COLLECTION);
        if (!collection.isPoolSet() || collection.tokenPoolCount() < 4) return;
        uint256 price = collection.tokenPrice();
        if (price == 0) return;

        _openMinting(collection);
        uint256 beforePool = collection.tokenPoolCount();
        uint256 publicMint = _mintOne(collection, address(this), price, 11);
        require(collection.tokenPoolCount() == beforePool - 1, "pool not reduced");
        require(publicMint >= 1 && publicMint <= 10000, "token id out of range");

        // Paused: public mint reverts with the collection's own message.
        vm.prank(collection.owner());
        collection.setPaused(true);
        vm.deal(address(this), price);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Please wait until unpaused"));
        collection.mint{value: price}(new bytes32[](0), 1, 12);
        vm.prank(collection.owner());
        collection.setPaused(false);

        // airdropUser is owner-only and also picks a random ID.
        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "Ownable: caller is not the owner")
        );
        collection.airdropUser(address(0xCAFE), 1, 13);
        vm.recordLogs();
        vm.prank(collection.owner());
        collection.airdropUser(address(0xCAFE), 1, 13);
        uint256 airdropId = _lastMintId();
        require(airdropId != 0, "no airdrop Mint event");
        require(airdropId != publicMint, "airdrop repeated a token id");
        require(collection.ownerOf(airdropId) == address(0xCAFE), "airdrop wrong owner");
    }

    /// Mint actual fresh IDs, lock the three agreed rights in the fresh vault,
    /// fund each ERC-6551 account with its own WETH, verify the backing
    /// independently, and redeem 1 WETH for 1 ETH inside the account.
    function testForkThreeRightsInERC6551EndToEnd() public {
        if (!_fork()) return;
        IExposedWallsFresh collection = IExposedWallsFresh(COLLECTION);
        if (!collection.isPoolSet() || collection.tokenPoolCount() < 8) return;
        uint256 price = collection.tokenPrice();
        if (price == 0) return;
        _openMinting(collection);

        (EWBWhaleVaultFresh vault, EWBTokenBoundAccount implementation) = _deployModule();
        uint256[3] memory ids = _mintThreeFresh(collection, price);
        _assignThreeTiers(vault, ids);
        for (uint256 i = 0; i < 3; i++) {
            _lockAndFund(
                vault, implementation, collection, ids[i], i == 0 ? 22 ether : 315 ether
            );
        }
        require(vault.totalLockedFaceETH() == 652 ether, "total face not 652 ETH");

        _requireBacked(vault, implementation, ids);
        _requireWithdrawStaysInAccount(vault, ids);
        _requireExcluded636Refused(vault, collection);

        // The collection still mints after the three locks: its mint reads no
        // vault lock, so a locked right is not enforced by the collection.
        uint256 extra = _mintOne(collection, address(0xBEEF), price, 2100);
        require(collection.ownerOf(extra) == address(0xBEEF), "collection mint blocked");
    }

    function _deployModule()
        private
        returns (EWBWhaleVaultFresh vault, EWBTokenBoundAccount implementation)
    {
        MockChainlinkFeed feed =
            new MockChainlinkFeed(8, int256(ETH_USD_ANSWER), block.timestamp);
        EWBFloorOracleFresh oracle = new EWBFloorOracleFresh(address(feed));
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether);
        implementation = new EWBTokenBoundAccount();
        vault = new EWBWhaleVaultFresh(address(oracle), address(implementation));
    }

    function _mintThreeFresh(IExposedWallsFresh collection, uint256 price)
        private
        returns (uint256[3] memory ids)
    {
        uint256 found;
        for (uint256 attempt = 0; attempt < 8 && found < 3; attempt++) {
            uint256 id = _mintOne(collection, OWNER, price, 2000 + attempt);
            if (id == 636 || id == 640) continue;
            bool seen;
            for (uint256 k = 0; k < found; k++) {
                if (ids[k] == id) seen = true;
            }
            if (!seen) {
                ids[found] = id;
                found++;
            }
        }
        require(found == 3, "could not mint three fresh ids");
    }

    function _assignThreeTiers(EWBWhaleVaultFresh vault, uint256[3] memory ids) private {
        uint256[] memory tierIds = new uint256[](3);
        uint8[] memory tiers = new uint8[](3);
        for (uint256 i = 0; i < 3; i++) {
            tierIds[i] = ids[i];
        }
        tiers[0] = 1;
        tiers[1] = 0;
        tiers[2] = 0;
        vm.prank(OWNER);
        vault.setTokenTiers(tierIds, tiers);
    }

    function _requireBacked(
        EWBWhaleVaultFresh vault,
        EWBTokenBoundAccount implementation,
        uint256[3] memory ids
    ) private {
        EWBBackingVerifier verifier = new EWBBackingVerifier(address(implementation));
        (
            EWBBackingVerifier.RightRead[3] memory reads,
            bool allConfirmed,
            uint256 confirmedTotal,
            uint256 targetTotal
        ) = verifier.readThree(ids);
        require(allConfirmed, "backing not confirmed");
        require(confirmedTotal == 652 ether && targetTotal == 652 ether, "confirmed 652 ETH");
        for (uint256 i = 0; i < 3; i++) {
            require(reads[i].confirmed, "right not backed");
            require(reads[i].account == vault.tokenAccount(ids[i]), "wrong account read");
        }
    }

    /// 1 WETH = 1 ETH by withdraw, paid to the account, not the admin EOA,
    /// and not touching the other accounts.
    function _requireWithdrawStaysInAccount(EWBWhaleVaultFresh vault, uint256[3] memory ids)
        private
    {
        address account0 = vault.tokenAccount(ids[0]);
        uint256 adminEthBefore = OWNER.balance;
        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account0)).execute(
            WETH, 0, abi.encodeWithSelector(bytes4(keccak256("withdraw(uint256)")), 1 ether), 0
        );
        require(account0.balance == 1 ether, "withdraw ETH not in the account");
        require(OWNER.balance == adminEthBefore, "withdraw paid the admin EOA");
        require(IERC20Fresh(WETH).balanceOf(account0) == 21 ether, "weth not reduced 1:1");
        require(
            IERC20Fresh(WETH).balanceOf(vault.tokenAccount(ids[1])) == 315 ether,
            "another account changed"
        );
    }

    function _requireExcluded636Refused(
        EWBWhaleVaultFresh vault,
        IExposedWallsFresh collection
    ) private {
        try collection.ownerOf(636) returns (address holder636) {
            if (holder636 == OWNER) {
                uint256[] memory one = new uint256[](1);
                one[0] = 636;
                vm.prank(OWNER);
                vm.expectPartialRevert(EWBWhaleVaultFresh.ExcludedTokenId.selector);
                vault.lockMintingRights(one, "excluded 636", block.timestamp + 30 days);
            }
        } catch {}
    }

    function _lockAndFund(
        EWBWhaleVaultFresh vault,
        EWBTokenBoundAccount implementation,
        IExposedWallsFresh collection,
        uint256 tokenId,
        uint256 amount
    ) private {
        // Open the token's canonical ERC-6551 account and fund it with its own
        // WETH before the right is bound, as the vault requires.
        address account = IERC6551RegistryFresh(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, tokenId
        );
        require(account.code.length != 0, "account has no code");
        (uint256 chainId, address tokenContract, uint256 boundId) =
            IERC6551TokenFresh(account).token();
        require(chainId == 1 && tokenContract == COLLECTION && boundId == tokenId, "binding");

        vm.deal(account, amount);
        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account)).execute(
            WETH, amount, abi.encodeWithSelector(bytes4(keccak256("deposit()"))), 0
        );
        require(IERC20Fresh(WETH).balanceOf(account) == amount, "weth not funded");

        uint256[] memory one = new uint256[](1);
        one[0] = tokenId;
        vm.prank(OWNER);
        vault.lockMintingRights(one, "EWB fresh right", block.timestamp + 365 days);
        require(collection.ownerOf(tokenId) == OWNER, "collection owner changed");
        require(vault.tokenAccount(tokenId) == account, "lock account");
    }

    /// The fresh oracle reads the real Chainlink ETH/USD feed through the
    /// canonical AggregatorV3 interface.
    function testForkFreshOracleReadsTheRealChainlinkFeed() public {
        if (!_fork()) return;
        address feedAddress;
        try ILiveOracleETHUSDFresh(LIVE_ORACLE).ETH_USD_FEED() returns (address f) {
            feedAddress = f;
        } catch {
            return;
        }
        if (feedAddress.code.length == 0) return;

        EWBFloorOracleFresh freshOracle = new EWBFloorOracleFresh(feedAddress);
        vm.prank(OWNER);
        freshOracle.setChainlinkMaxAge(30 days);
        uint256 freshUsd = freshOracle.getETHUSDPrice();
        require(freshUsd > 0, "fresh oracle read zero");

        try ILiveOracleETHUSDFresh(LIVE_ORACLE).getETHUSDPrice() returns (uint256 liveUsd) {
            require(freshUsd == liveUsd, "fresh ETH/USD differs from the live oracle");
        } catch {}
    }
}
