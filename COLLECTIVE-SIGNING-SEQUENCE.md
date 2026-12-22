# Collective minting-rights escrow lock — signing sequence (NOT SIGNABLE YET)

Chain 1. Owner/controller/beneficiary 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf.
Rights 9332 (315 ETH), 9246 (315 ETH), 8949 (22 ETH): 652 ETH recorded face.
Term 730 days. Feed 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419.
No borrowing, liquidation, NFT transfer or approval.

**The primary collateral is the restricted NFT minting rights supporting the
proposed USDC credit facility — not deposited ETH.** The separate native-ETH
ring-fence (`EWBRingFence6551`) is not this route and adds no whole-face ETH
deposit requirement to the collective lock.

The original minting-rights vault is `EWBWhaleVaultFresh.sol`. Its collective
lock is one call:

`lockMintingRights([9332, 9246, 8949], purpose, expiresAt)`

It supports multiple rights in one lock. Limits: 700 ETH maximum individual
lock face, 6,391 ETH total vault credit ceiling; 652 ETH fits both.

1. Compile and fork-test the fresh `EWBWhaleVaultFresh`, fresh oracle,
   collective gate and collective token. Verify exact bytecode and owner.
2. Deploy implementation, fresh oracle and fresh vault with verified
   constructor arguments; record receipts and addresses. Set tier floors 0=315
   ether, 1=22 ether; assign tiers 9332=0, 9246=0, 8949=1; lock tiers; record
   the fresh feed round and timestamp.
3. Verify actual NFT ownership and the existing fresh-vault bindings. No new
   native-ETH lien or whole-face ETH deposit is part of the collective gate.
4. Owner signs the **one collective lock** call on the fresh vault:
   `lockMintingRights([9332,9246,8949], purpose, expiresAt = lock time + 730
   days)`. Simulate it, keep the receipt, and verify `getLock`, the token links,
   face 652 ETH, active/bound/not liquidated and the expiry. This is not the
   standalone token deployment and is not the lifecycle vault route.
5. Deploy `EWBCollectiveLockGate` with the actual fresh vault address; verify
   `confirmed()` and `confirmedFaceUSD()` at a recorded block. The gate reads
   the fresh vault's existing oracle, checks one collective lock of the three
   rights, 652 ETH face, 730-day expiry and not liquidated.
6. Deploy the dedicated USDC escrow and `EWBCollectiveAtomicToken` after the
   collective lock is confirmed; then `UsdcEscrowLeg.setBackingToken(token)` for
   the reciprocal link. Transfers require the gate confirmed, the reciprocal
   escrow link and reserve backing. Do not issue the standalone
   `AtomicErc6551Token` or count the reserve twice.
7. Show chain, from, to, value, calldata, nonce, fees, simulation and the
   Etherscan contract write page for each verified transaction. No signing
   request until actual addresses and calldata are established.

## Corrections and remaining enforcement issues — 2026-12-22

- The collective gate was connected to the native-ETH-backed
  `EWBWhaleVaultLifecycle` instead of the original minting-rights vault. It now
  reads `EWBWhaleVaultFresh` and confirms one collective lock of 9332, 9246 and
  8949 (652 ETH, 730 days). Commit `157b7cb`; updated integration test.
- The gate's oracle defect was fixed: it now casts `vault.oracle()` and verifies
  `ethUsdFeed() == FEED`, rather than deploying a second fresh oracle with the
  vault's oracle contract as the feed.
- `test/CollectiveIntegration.t.sol` checks the gate uses the fresh vault and its
  oracle, reads not confirmed with no collective lock, and that the escrow
  accepts only a token whose `backingAddress()` points back at it. Compilation:
  solc 0.8.19 / paris / optimizer 200, 0 errors. Targeted fork tests are not
  run here.
- **Expiry enforcement committed in `263e19b`:** `EWBWhaleVaultFresh.unlockMintingRights`
  now reverts `LockNotExpired` before the debt check while `block.timestamp <
  lock.expiresAt`. The collective face and oracle valuation are unchanged.
- **Remaining enforcement issue:** the vault's `liquidateLock` flag does not
  independently establish recoverable proceeds or enforce restrictions in an
  external minting contract. Verify that before the rights are treated as
  enforceable collateral.
- **Compilation:** the updated fresh vault and changed contracts/test compile
  with solc-js 0.8.19 (paris, optimizer 200), 0 errors; fresh vault creation
  bytecode is 15,297 bytes. Targeted fork regression is not run here, the
  external minting-rights enforcement is not verified, and the unsigned
  deployment transaction and authentic signing hash await verified deployment
  addresses and constructor arguments. The signing package is incomplete.
- Live baseline (block 26,683,181): rights 9332, 9246 and 8949 are held by the
  owner wallet. The fresh vault is not deployed; no verified deployment address
  or collective lock exists. This baseline does not treat the older verified
  vault as the fresh collective lock.
- Signing is disabled at https://ewbwhalevaultv2-tp4t--preview.freemilk.app/.
  The old standalone preview payload is obsolete for this route — do not sign it.
  Nothing was signed, deployed or moved; lending and liquidation remain HOLD.

## Negotiated credit-line escrow mandate

The collective rights lock is preparation for a separately negotiated USDC credit line, not an instant collection-floor NFT pawn. The owner authorizes preparation of the rights escrow only. No parent NFT transfer, approval, borrowing, liquidation, or additional native ETH deposit is authorized by this mandate.

Before lender-facing release, verify that the actual minting authority enforces the vault lock, that rights cannot be exercised or pledged through an alternative path, and that recovery is enforceable against the agreed collateral and capped at the outstanding contractual obligation. A liquidation flag alone is not recovery. Lender identity, acceptance, funding, credit terms and recovery mechanism require separate approval. Do not represent any third-party platform as accepting this instrument without confirmation.

Deployment signing packages must include exact compiled bytecode, constructor arguments, chain ID 1, owner, nonce, gas and fee parameters, successful simulation and the full unsigned transaction and signing hash. Etherscan broadcasting requires a signed raw transaction; a signing hash alone cannot be broadcast. Do not reuse the obsolete standalone payload. The fresh vault's exact 730-day expiry must be derived on chain or otherwise reconciled with the gate's exact timestamp equality before release.
