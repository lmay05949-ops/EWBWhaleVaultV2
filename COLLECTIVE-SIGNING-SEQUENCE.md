# Collective escrow signing sequence — NOT SIGNABLE YET

Chain 1. Owner/beneficiary 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf.
Rights 9332 (315 ETH), 9246 (315 ETH), 8949 (22 ETH). Term 730 days from each binding.
Feed 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419.
No borrowing, liquidation, NFT transfer or approval.

1. Compile and fork-test patched account, fresh oracle, lifecycle vault and collective gate. Verify exact bytecode and owner.
2. Deploy implementation, oracle and vault with verified constructor arguments. Record receipts and addresses. Set tier floors 0=315 ether, 1=22 ether; assign rights tiers [0,0,1]. Record fresh feed round and timestamp.
3. Verify NFT ownership and canonical ERC-6551 account addresses; create missing accounts and verify deployed code and binding. Read actual native collateral. STOP if any collateral is missing; no automatic funding or simulated balance counts as a deposit.
4. For each right, owner signs account.setLien(vault,face), vault.reserveRight(tier,purpose,expiry), then vault.bindRight(actualLockId,rightId). Simulate each transaction and obtain receipt before advancing. Verify lien controller, amount and expiry. These are separate owner transactions, not an atomic batch.
5. Deploy collective gate with actual vault address. Verify confirmed() and confirmedFaceUSD() at a recorded block. STOP on any failed check.
6. Dedicated USDC escrow and token integration remain unfinished. Do not issue the existing standalone Atomic token or count the same reserve twice. No instrument issuance until reciprocal escrow linkage and collective gate are implemented and tested.
7. For each verified transaction show chain, from, to, value, calldata, nonce, fees, simulation and Etherscan contract write page when verified. No signing request until the actual addresses and calldata are established.

Current state: source preparation only. No live receipts, no verified deployment addresses, no confirmed collateral. Existing preview payload is obsolete for this route. Do not sign it.


## Integration status — 2026-12-22

- Collective token `EWBCollectiveAtomicToken.sol` and reciprocal escrow linkage
  committed (`527bb03`, `161e7db`). The standalone `AtomicErc6551Token.sol` is
  retained for compatibility only; do not issue it on this route.
- Integration defect fixed in `1d7d357`: `EWBCollectiveLockGate` had constructed
  a second `EWBFloorOracleFresh` with `vault.oracle()` as if it were the
  Chainlink feed. The vault's oracle is already the fresh oracle and has no
  `decimals()`, so the gate constructor reverted. The gate now casts
  `vault.oracle()`, checks its code and verifies `ethUsdFeed() == FEED`.
- Tests added: `test/CollectiveIntegration.t.sol` (gate keeps the vault's fresh
  oracle; the escrow accepts only a token whose `backingAddress()` points back at
  the escrow). Compilation check: solc 0.8.19, paris, optimizer 200, 0 errors.
  Targeted fork tests are still not run here.
- Read-only baseline at block 26,683,181 (2026-12-22T03:14:59Z): `ownerOf` of
  9332, 9246 and 8949 is the owner wallet; verified vault `lockCount` is 0,
  `tiersLocked` is true, `tokenIdToLockId` is 0 and `isMintingRightLocked` is
  false for all three; canonical accounts for the recorded implementation
  `0xCe3f…f0FC` (`0xce63457…f59d`, `0x3cce9e…348c`, `0xaeab52…608f`) have code
  `0x` and 0 ETH. Actual native collateral is missing: STOP at step 3; no
  automatic funding or simulated balance is counted as a deposit.
- Signing interface at https://ewbwhalevaultv2-tp4t--preview.freemilk.app/ now
  shows this collective sequence and remains disabled. No wallet is connected and
  no signing request, Etherscan signing transaction, receipt or deployment exists.
  No assets were moved; lending and liquidation remain on HOLD.
