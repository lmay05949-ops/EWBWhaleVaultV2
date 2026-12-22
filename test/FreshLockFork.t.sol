// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/AtomicErc6551Token.sol";
import "../contracts/SelectiveLayerPull.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBWhaleVaultFresh.sol";
import "../contracts/EWBTokenBoundAccount.sol";
import "../contracts/CircleMintSettlementGate.sol";
import "../contracts/UsdcEscrowLeg.sol";
import "../contracts/EWBCreditBridge.sol";
import "../contracts/ForkUsdcGorilla.sol";
import "../contracts/SettlementGatewayAdapter.sol";

interface VmFresh {
    function prank(address sender) external;
    function deal(address who, uint256 balance) external;
    function expectRevert() external;
    function expectRevert(bytes4 selector) external;
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
}

interface IRegFresh {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address account);
}

interface IAcctFresh {
    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory);
}

interface IWethFresh {
    function deposit() external payable;
}

interface IERC721Fresh {
    function ownerOf(uint256 tokenId) external view returns (address);
}

// Two-sided escrow fork proof: leg A (the confirmed lock inside the token's
// ERC-6551 account) and leg B (the USDC escrow, which is also the atomic
// token's backing address, so the 1:1 USDC backing sits in the escrow).
// No mock: the real collection, USDC, WETH and canonical registry are read;
// the contracts under test are deployed from their own source in the fork
// VM by the owner's prank. Runs only when FORK_RPC_URL is set.
contract FreshLockForkTest {
    VmFresh private constant vm = VmFresh(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant ETH_USD_FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;

    uint256 private constant EPIC_FACE = 315 ether;
    uint256 private constant ONE_UNIT = 1e12;

    function _fork() private {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
    }

    function _route()
        private
        returns (
            AtomicErc6551Token token,
            EWBWhaleVaultFresh vault,
            SelectiveLayerPull layer,
            CircleMintSettlementGate gate,
            EWBTokenBoundAccount impl
        )
    {
        EWBFloorOracleFresh oracle = new EWBFloorOracleFresh(ETH_USD_FEED);
        vm.prank(OWNER);
        oracle.setTierFloor(0, EPIC_FACE);
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);
        // The fork's latest block can sit just past the feed's one-hour
        // window (3,612 s old in one run), so the test widens the window on
        // its own fresh oracle; the check itself is unchanged.
        vm.prank(OWNER);
        oracle.setChainlinkMaxAge(7 days);

        impl = new EWBTokenBoundAccount();
        vault = new EWBWhaleVaultFresh(address(oracle), address(impl));

        // Leg B: the USDC escrow, and the atomic token's own backing address,
        // so the 1:1 USDC backing sits in the escrow contract. One base unit
        // is transferred by the owner, so the supply reads 1 unit (1e12).
        UsdcEscrowLeg escrow = new UsdcEscrowLeg();
        vm.prank(OWNER);
        IERC20Selective(USDC).transfer(address(escrow), 1);

        vm.prank(OWNER);
        token = new AtomicErc6551Token("EWB Atomic 6551", "EWBA6551", address(escrow));
        // Link the escrow to the Atomic token once: from here the escrow can
        // only release the USDC above the Atomic reserve.
        vm.prank(OWNER);
        escrow.setBackingToken(address(token));
        uint256 supply = token.totalSupply();
        uint256 perCall = supply / 4;
        uint256 perLock = supply / 2;

        vm.prank(OWNER);
        layer = new SelectiveLayerPull(
            address(token),
            address(vault),
            address(oracle),
            address(0),
            address(escrow),
            perCall,
            perLock
        );

        vm.prank(OWNER);
        gate = new CircleMintSettlementGate(OWNER, address(layer), address(0), 1000e6);
    }

    function _lock(
        EWBWhaleVaultFresh vault,
        EWBTokenBoundAccount impl,
        uint256 tokenId,
        uint8 tier
    ) private returns (uint256 lockId) {
        require(
            IERC721Fresh(COLLECTION).ownerOf(tokenId) == OWNER,
            "the token is not held by the owner wallet at this fork block"
        );
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        uint8[] memory tiers = new uint8[](1);
        tiers[0] = tier;

        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        vm.prank(OWNER);
        lockId = vault.reserveRight(tier, "right-backed lock for USDC drawdown", 0);

        address acct = IRegFresh(REGISTRY).createAccount(
            address(impl), bytes32(0), 1, COLLECTION, tokenId
        );
        vm.deal(acct, EPIC_FACE + 1 ether);
        vm.prank(OWNER);
        IAcctFresh(acct).execute(
            WETH, EPIC_FACE, abi.encodeWithSelector(IWethFresh.deposit.selector), 0
        );

        vm.prank(OWNER);
        vault.bindRight(lockId, tokenId);
    }

    function testForkA1LockConfirmed() public {
        _fork();
        if (block.chainid != 1) return;
        (, EWBWhaleVaultFresh vault, SelectiveLayerPull layer,, EWBTokenBoundAccount impl) =
            _route();

        uint256 lockId = _lock(vault, impl, 9332, 0);
        require(lockId != 0, "no lock id");
        require(!layer.lockConfirmed(0), "lock 0 reads confirmed");
        require(layer.lockConfirmed(lockId), "the fresh lock does not read confirmed");
        require(vault.lockBound(lockId), "the lock does not read bound");
        require(vault.isMintingRightLocked(9332), "the right does not read locked");
        require(layer.usdcEscrowCovered(), "leg B does not read covered");
    }

    function testForkA2CherryPickPull() public {
        _fork();
        if (block.chainid != 1) return;
        (AtomicErc6551Token token, EWBWhaleVaultFresh vault, SelectiveLayerPull layer,,
            EWBTokenBoundAccount impl) = _route();

        // The three fresh rights: 22 / 315 / 315 ETH face (652 ETH combined).
        uint256 lockA = _lock(vault, impl, 9332, 0);
        uint256 lockB = _lock(vault, impl, 9246, 0);
        uint256 lockC = _lock(vault, impl, 8949, 1);
        require(vault.totalLockedFaceETH() == 652 ether, "not the three-right 652 ETH face");
        require(layer.usdcEscrowCovered(), "leg B does not read covered");

        uint256 amount = ONE_UNIT / 4;
        vm.prank(OWNER);
        token.transfer(address(layer), amount * 2 * 2);

        uint256 ownerBefore = token.balanceOf(OWNER);
        vm.prank(OWNER);
        layer.pull(lockA, amount);
        require(token.balanceOf(OWNER) == ownerBefore + amount, "owner did not receive it");
        require(layer.pulledUnits(lockA) == amount, "slice A total is wrong");
        require(layer.pulledUnits(lockB) == 0, "slice B moved");
        require(layer.trancheCount() == 1, "tranche count is wrong");

        vm.prank(OWNER);
        layer.pull(lockB, amount);
        require(layer.pulledUnits(lockB) == amount, "slice B total is wrong");
        require(layer.pulledUnits(lockA) == amount, "slice A moved again");
        require(layer.trancheCount() == 2, "second tranche was not counted");

        vm.prank(OWNER);
        layer.pull(lockC, amount);
        require(layer.pulledUnits(lockC) == amount, "slice C total is wrong");
        require(layer.trancheCount() == 3, "third tranche was not counted");

        // A fourth slice is refused and nothing moves.
        uint256 lockD = _lock(vault, impl, 7951, 0);
        uint256 ownerBeforeD = token.balanceOf(OWNER);
        vm.prank(OWNER);
        vm.expectRevert();
        layer.pull(lockD, amount / 2);
        require(layer.trancheCount() == 3, "a fourth tranche opened");
        require(layer.pulledUnits(lockD) == 0, "the fourth slice moved");
        require(token.balanceOf(OWNER) == ownerBeforeD, "the pull moved tokens");

        // The reserve is enforced: release can take only the surplus above the
        // Atomic token's supply; the reserve itself cannot be withdrawn.
        address escrow = layer.usdcEscrow();
        require(escrow != address(0), "no escrow leg wired");
        require(
            UsdcEscrowLeg(escrow).reserveUsdc() == UsdcEscrowLeg(escrow).usdcBalance(),
            "the reserve is not the Atomic supply"
        );
        vm.prank(OWNER);
        IERC20Selective(USDC).transfer(escrow, 2);
        uint256 ownerBeforeSurplus = IERC20Selective(USDC).balanceOf(OWNER);
        vm.prank(OWNER);
        UsdcEscrowLeg(escrow).release(2);
        require(
            IERC20Selective(USDC).balanceOf(OWNER) == ownerBeforeSurplus + 2,
            "the surplus was not released"
        );
        vm.prank(OWNER);
        vm.expectRevert();
        UsdcEscrowLeg(escrow).release(1);
        require(layer.usdcEscrowCovered(), "leg B stopped reading covered");
        require(token.balanceOf(OWNER) == ownerBeforeD, "the pull moved tokens");
    }

    function testForkA3SettlementGate() public {
        _fork();
        if (block.chainid != 1) return;
        (AtomicErc6551Token token, EWBWhaleVaultFresh vault, SelectiveLayerPull layer,
            CircleMintSettlementGate gate, EWBTokenBoundAccount impl) = _route();

        require(gate.settledUsdc() == IERC20Selective(USDC).balanceOf(OWNER), "read is wrong");
        require(!gate.circleSettled(), "nothing was stated yet");
        require(!gate.gatesReady(0), "lock 0 reads ready");
        require(token.totalSupply() == ONE_UNIT, "the supply read changed");

        vm.prank(OWNER);
        vm.expectRevert();
        gate.recordAttestation(OWNER, 2000e6, block.timestamp, keccak256("above cap"));
        require(gate.attestationCount() == 0, "an above-cap attestation was recorded");

        vm.prank(OWNER);
        gate.recordAttestation(OWNER, 1, block.timestamp, keccak256("stated settlement"));
        require(gate.attestationCount() == 1, "attestation was not recorded");
        require(gate.circleSettled(), "the stated settlement does not read settled");

        // A revoked (stale) attestation reads false again.
        vm.prank(OWNER);
        gate.revokeAttestation();
        require(!gate.circleSettled(), "a revoked attestation still reads settled");

        vm.prank(address(0xBEEF));
        vm.expectRevert();
        gate.revokeAttestation();
        require(gate.attestationCount() == 1, "a non-owner revoked the attestation");

        uint256 lockId = _lock(vault, impl, 9332, 0);
        require(gate.gatesReady(lockId) == layer.lockConfirmed(lockId), "gate summary differs");
    }

    // The real EWBCreditBridge, financed on the fork: a non-zero
    // outstandingDebt(lockId) blocks the gate while the lock still reads
    // confirmed.
    function testForkA4NonZeroDebtBlocks() public {
        _fork();
        if (block.chainid != 1) return;
        (, EWBWhaleVaultFresh vault, SelectiveLayerPull layer,, EWBTokenBoundAccount impl) =
            _route();

        // The bridge's owner is its deployer — this test contract — so the
        // owner-only configuration is called from here, not from OWNER.
        EWBCreditBridge bridge = new EWBCreditBridge();
        bridge.setVault(address(vault));
        bridge.setOracle(vault.oracle());
        bridge.setUsdc(USDC);
        bridge.setFundingAddress(OWNER);
        bridge.setLtvBps(3000);
        bridge.setMaxPerLockUsdc(1000e6);

        vm.prank(OWNER);
        CircleMintSettlementGate gate =
            new CircleMintSettlementGate(OWNER, address(layer), address(bridge), 1000e6);

        uint256 lockId = _lock(vault, impl, 9332, 0);
        require(layer.lockConfirmed(lockId), "the lock does not read confirmed");
        require(bridge.outstandingDebt(lockId) == 0, "debt before is not zero");
        require(gate.gatesReady(lockId), "the gate is not ready before the draw");

        vm.prank(OWNER);
        IUsdcApprove(USDC).approve(address(bridge), 1000e6);
        // The borrower is a different address from the funding wallet: the
        // bridge checks the borrower's balance rose by the principal.
        bridge.finance(lockId, address(0xBEEF), 1000000);

        require(bridge.outstandingDebt(lockId) > 0, "no debt was recorded");
        require(layer.lockConfirmed(lockId), "the lock stopped reading confirmed");
        require(!gate.gatesReady(lockId), "a non-zero debt still reads ready");
    }
    function testForkA5LayerToken() public {
        _fork();
        if (block.chainid != 1) return;
        (AtomicErc6551Token token, EWBWhaleVaultFresh vault, SelectiveLayerPull layer,,
            EWBTokenBoundAccount impl) = _route();

        uint256 lockId = _lock(vault, impl, 9332, 0);
        require(layer.lockConfirmed(lockId), "the lock does not read confirmed");

        // The escrow address is read before the prank: the staticcall would
        // otherwise consume it and the constructor would see the test contract.
        // One extra base unit above the Atomic reserve gives the escrow a
        // releasable surplus, so the layer token can read short.
        address escrowAddress = layer.usdcEscrow();
        vm.prank(OWNER);
        IERC20Selective(USDC).transfer(escrowAddress, 1);
        vm.prank(OWNER);
        ForkUsdcGorilla gorilla = new ForkUsdcGorilla(
            "Fork USDC Gorilla", "GORILLA", escrowAddress, address(layer), address(token),
            lockId
        );

        uint256 supply = gorilla.totalSupply();
        require(supply == 2 * ONE_UNIT, "the supply is not the escrow USDC read");
        require(gorilla.balanceOf(OWNER) == supply, "the supply is not at the owner");
        require(gorilla.decimals() == 18, "decimals is not 18");
        require(gorilla.fullyBacked(), "the token does not read fully backed");

        uint256 half = supply / 2;
        vm.prank(OWNER);
        gorilla.transfer(address(0xBEEF), half);
        require(gorilla.balanceOf(address(0xBEEF)) == half, "the transfer did not land");

        // Only the surplus (1 base unit) can be released: the escrow then
        // reads short of the layer token's supply and the transfer is refused,
        // while the Atomic reserve itself stays.
        // One extra base unit above the Atomic reserve gave the escrow a
        // releasable surplus; the reserve is the Atomic supply in USDC base
        // units (1e12 slice units / 1e12 = 1 base unit).
        address escrow = layer.usdcEscrow();
        require(
            UsdcEscrowLeg(escrow).reserveUsdc() == 1, "reserve is not the Atomic supply"
        );
        vm.prank(OWNER);
        UsdcEscrowLeg(escrow).release(1);
        require(!gorilla.fullyBacked(), "the token still reads fully backed");
        vm.prank(OWNER);
        vm.expectRevert();
        gorilla.transfer(address(0xBEEF), ONE_UNIT / 8);
        require(gorilla.balanceOf(OWNER) == supply - half, "a short escrow still moved");
        // A further release would take the Atomic reserve: refused.
        vm.prank(OWNER);
        vm.expectRevert();
        UsdcEscrowLeg(escrow).release(1);

        // Put leg B back, then drop leg A: the lock stops reading confirmed.
        vm.prank(OWNER);
        IERC20Selective(USDC).transfer(escrow, 1);
        require(gorilla.fullyBacked(), "the token does not read backed again");
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(!layer.lockConfirmed(lockId), "the lock still reads confirmed");
        require(!gorilla.fullyBacked(), "an unlocked lock still reads backed");
        vm.prank(OWNER);
        vm.expectRevert();
        gorilla.transfer(address(0xBEEF), ONE_UNIT / 8);
        require(gorilla.balanceOf(OWNER) == supply - half, "an unlocked lock still moved");

        require(token.totalSupply() == ONE_UNIT, "the atomic supply read changed");
    }
    function testForkA6AlternateGateway() public {
        _fork();
        if (block.chainid != 1) return;

        SettlementGatewayAdapter gateway =
            new SettlementGatewayAdapter(address(0xBEEF), 7 days);
        bytes32 refOk = keccak256("otc trade ref");
        bytes32 refNever = keccak256("never recorded");

        require(!gateway.railSettled(refOk), "settled before any proof");
        require(gateway.settlementRef() == bytes32(0), "a ref read before any proof");

        vm.prank(OWNER);
        gateway.recordProof(refOk, 1000000, block.timestamp);
        require(gateway.railSettled(refOk), "a valid proof does not read settled");
        require(gateway.settlementRef() == refOk, "settlementRef is wrong");
        require(!gateway.railSettled(refNever), "an unrecorded ref reads settled");

        bytes32 refNotOwner = keccak256("non owner");
        vm.prank(address(0xBEEF));
        vm.expectRevert();
        gateway.recordProof(refNotOwner, 1, block.timestamp);
        require(!gateway.railSettled(refNotOwner), "a non-owner proof was recorded");

        vm.prank(OWNER);
        gateway.revokeProof(refOk);
        require(!gateway.railSettled(refOk), "a revoked proof reads settled");

        bytes32 refOld = keccak256("stale");
        vm.prank(OWNER);
        gateway.recordProof(refOld, 1, block.timestamp - 8 days);
        require(!gateway.railSettled(refOld), "a stale proof reads settled");

        (uint256 amount,,, bool active) = gateway.proofOf(refOld);
        require(amount == 1 && active, "proofOf read is wrong");
    }

    function testForkDepositEthFromOwnerWalletIntoAccount() public {
        _fork();
        if (block.chainid != 1) return;
        require(IERC721Fresh(COLLECTION).ownerOf(9332) == OWNER, "not owner at fork");

        EWBTokenBoundAccount impl = new EWBTokenBoundAccount();
        address acct = IRegFresh(REGISTRY).createAccount(
            address(impl), bytes32(0), 1, COLLECTION, 9332
        );
        require(acct.code.length != 0, "no account code");
        (uint256 chainId, address tokenContract, uint256 tokenId) =
            EWBTokenBoundAccount(payable(acct)).token();
        require(chainId == 1 && tokenContract == COLLECTION && tokenId == 9332, "binding");

        // Fork-only: vm.deal creates ETH in the owner wallet for this test, not on Mainnet.
        vm.deal(OWNER, 2 ether);
        uint256 ownerBefore = OWNER.balance;
        vm.prank(OWNER);
        (bool ok,) = acct.call{value: 0.25 ether}("");
        require(ok, "eth transfer failed");
        require(acct.balance == 0.25 ether, "account did not receive eth");
        require(OWNER.balance == ownerBefore - 0.25 ether, "owner balance did not fall");

        // The owner can spend part of the account's ETH through ERC-6551 execute.
        vm.prank(OWNER);
        IAcctFresh(acct).execute(OWNER, 0.10 ether, "", 0);
        require(acct.balance == 0.15 ether, "account did not spend eth");
        require(OWNER.balance == ownerBefore - 0.15 ether, "owner did not receive eth back");
    }

    function testForkHardLockThreeRightsOnClone730Days() public {
        _fork();
        if (block.chainid != 1) return;

        IOldVault vault = IOldVault(0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08);
        IOldOracle oracle = IOldOracle(0x5a82a37899219f58cBd21D7F1873554eb5A21bEe);
        uint256[3] memory ids = [uint256(9332), 9246, 8949];

        require(IERC721Fresh(COLLECTION).ownerOf(ids[0]) == OWNER, "9332 not owner");
        require(IERC721Fresh(COLLECTION).ownerOf(ids[1]) == OWNER, "9246 not owner");
        require(IERC721Fresh(COLLECTION).ownerOf(ids[2]) == OWNER, "8949 not owner");
        require(!vault.tiersLocked(), "clone tiers already locked");
        uint256 beforeCount = vault.lockCount();
        uint256 beforeTotal = vault.totalLockedFaceETH();

        // The clone uses the old single-floor oracle. The three-right average
        // face is 652 / 3 ETH; set that floor so the 5% batch check passes.
        vm.prank(OWNER);
        oracle.setManualFloor(217_333_333_333_333_333_333);
        uint256[] memory tokenIds = new uint256[](3);
        uint8[] memory tiers = new uint8[](3);
        tokenIds[0] = ids[0]; tiers[0] = 0;
        tokenIds[1] = ids[1]; tiers[1] = 0;
        tokenIds[2] = ids[2]; tiers[2] = 1;
        vm.prank(OWNER);
        vault.setTokenTiers(tokenIds, tiers);
        vm.prank(OWNER);
        vault.lockTiers();

        uint256 expiresAt = block.timestamp + 730 days;
        vm.prank(OWNER);
        uint256 lockId = vault.lockMintingRights(
            tokenIds, "EWB collective 730-day hard lock", expiresAt
        );
        require(lockId == beforeCount + 1, "unexpected lock id");

        _checkCloneHardLock(vault, lockId, ids, expiresAt, beforeTotal);
    }

    function _checkCloneHardLock(
        IOldVault vault,
        uint256 lockId,
        uint256[3] memory ids,
        uint256 expiresAt,
        uint256 beforeTotal
    ) private {
        (uint256[] memory gotIds, uint256 faceETH, , uint256 lockedAt, uint256 gotExpiry, bool active, string memory purpose) =
            vault.getLock(lockId);
        require(gotIds.length == 3 && gotIds[0] == ids[0] && gotIds[1] == ids[1] && gotIds[2] == ids[2], "lock ids");
        require(faceETH == 652 ether, "face is not 652 ETH");
        require(gotExpiry == expiresAt && expiresAt >= lockedAt + 730 days, "expiry is not 730 days");
        require(active, "lock not active");
        require(keccak256(bytes(purpose)) == keccak256(bytes("EWB collective 730-day hard lock")), "purpose");
        for (uint256 i; i < 3; i++) {
            require(vault.tokenIdToLockId(ids[i]) == lockId, "token lock link");
            require(vault.isMintingRightLocked(ids[i]), "right not locked");
        }
        require(vault.totalLockedFaceETH() == beforeTotal + 652 ether, "total face");
    }
}

interface IUsdcApprove {
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IOldVault {
    function setTokenTiers(uint256[] calldata tokenIds, uint8[] calldata tiers) external;
    function lockTiers() external;
    function lockMintingRights(uint256[] calldata tokenIds, string calldata purpose, uint256 expiresAt)
        external
        returns (uint256 lockId);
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
    function tokenIdToLockId(uint256 tokenId) external view returns (uint256);
    function isMintingRightLocked(uint256 tokenId) external view returns (bool);
    function totalLockedFaceETH() external view returns (uint256);
    function lockCount() external view returns (uint256);
    function tiersLocked() external view returns (bool);
}

interface IOldOracle {
    function setManualFloor(uint256 floorETH) external;
}
