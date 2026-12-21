# Atomic route verification — 652 native ETH lock to USDC

Read-only check against the repository sources, 2026-12-21. Nothing is signed,
deployed, transferred or approved. The route is the Atomic Token
(`AtomicErc6551Token`) with the layer token (`ForkUsdcGorilla`) on top of the
USDC escrow leg (`UsdcEscrowLeg`) and the selective layer
(`SelectiveLayerPull`), gated on the vault's locks and read by
`CircleMintSettlementGate`.

## 1. The agreed configuration

| Term | Agreed |
| --- | --- |
| Route | Atomic Token (`ForkUsdcGorilla`) |
| Lock-up | 652 ETH face value |
| Backing target | 22 + 315 + 315 native ETH, segregated (one ERC-6551 account per right) |
| Duration | 365 days |
| Settlement currency | USDC |
| Beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Borrowing | Deferred |

## 2. What the sources support

- **Beneficiary.** `ForkUsdcGorilla` mints its whole fixed supply to `OWNER =
  0xc82A…46cf` (`ForkUsdcGorilla.sol` constructor), `AtomicErc6551Token` mints
  its whole supply to the same `OWNER`, and `UsdcEscrowLeg.release` sends USDC
  only to `OWNER`. Matches.
- **Native ETH collateral, USDC settlement.** The vault checks the right's own
  ERC-6551 account against its own face with the native ETH balance
  (`account.balance >= face` in `EWBWhaleVaultLifecycle._bind`); the account
  lien protects the same native ETH (`lienETH`, `address(this).balance` in
  `EWBTokenBoundAccount.execute`); no token is wrapped, held or read by the
  vault or the account. On the USDC side: `AtomicErc6551Token` is 1:1
  USDC-backed (supply = `USDC.balanceOf(backingAddress) * 1e12`,
  `fullyBacked()` read on every transfer); `ForkUsdcGorilla` supply =
  `UsdcEscrowLeg.usdcBalance() * 1e12` (18 decimals, 1 unit = 1 USDC), and
  every `transfer`/`transferFrom` reverts unless the escrow covers the whole
  supply, the chosen lock reads confirmed and the atomic token's
  `fullyBacked()` is true. `SelectiveLayerPull.pull` re-reads the USDC decimals
  (must be 6), `fullyBacked()`, the USDC ceiling and the escrow balance. No
  token debt is opened anywhere on this route; the layer's bridge read is
  skipped when no bridge is wired (borrowing deferred).
- **652 ETH face across three fresh rights.** The vault tier table prices tier
  0 at 315 ETH and tier 1 at 22 ETH; 315 + 315 + 22 = 652 ETH. The layer
  checks each recorded token's face from the vault's `calculateFaceValue`
  against that token's own tier floor within 500 bps, refuses 636 and 640, and
  refuses a token that is not locked or has no tier. `SelectiveLayerPull`
  allows **three** slices (`MAX_TRANCHES = 3`).
- **365 days.** `EWBWhaleVaultLifecycle.LOCK_TERM = 365 days`, fixed at
  binding (`expiresAt = boundAt + LOCK_TERM`). The layer's gate refuses an
  expired lock, so slicing stops at 365 days unless the loan is extended
  within the 730-day ceiling (`MAX_LOCK_TERM`). A Bound right that is never
  borrowed can be unlocked after 365 days without a loan (after its lien is
  released); the vault releases that lien only in Bound, Repaid or Resolved.

## 3. Mismatches found and fixed in source

1. **Three slices, not two.** `SelectiveLayerPull.MAX_TRANCHES` was 2 with
   docs naming "the two fresh locks" (630 ETH); a third right reverted
   `AboveTrancheCount`. Set to 3; the fork test uses three rights (9332 and
   9246 at 315 ETH, 8949 at 22 ETH: 652 ETH) and refuses a fourth slice.
2. **`lockLiquidated` missing on the lifecycle vault.** The layer calls it;
   added a read-only view to `EWBWhaleVaultLifecycle` (true for Defaulted or
   Resolved).
3. **Native ETH, not a wrapped token.** The collateral read, the account lien
   and the lien tests now use native ETH: `EWBWhaleVaultLifecycle` reads
   `account.balance` and has no token constant or token interface;
   `EWBTokenBoundAccount` holds `lienETH`, checks `address(this).balance` in
   `setLien` and `execute`, and has no token constant or token interface. The
   legacy `EWBWhaleVaultFresh` (tests only) still reads a wrapped token; it is
   not in the deploy stack.

## 4. Verified run (Cloud Build preview, source at these commits)

- `EWBLifecycleTest` 17 passed, 0 failed, including
  `testAccountLienKeepsEthForTheLender` (native ETH lien and ETH recovery)
  and `testBoundLockUnlocksAfter365DaysWithoutBorrowing`.
- `FreshLockForkTest` 6 passed, 0 failed, including the three-slice
  `testForkA2CherryPickPull` (652 ETH face).
- `SelectiveLayerPullForkTest` 3 passed, 0 failed.
- `ThreeRightSharedEscrowTest` 49 passed, 0 failed.
- Full preview run 75 passed, 0 failed, at fork block 26680172 (latest block,
  not pinned).

## 5. Still open / still requiring on-chain verification

- **Nothing is deployed.** `AtomicErc6551Token`, `UsdcEscrowLeg`,
  `SelectiveLayerPull`, `ForkUsdcGorilla`, `CircleMintSettlementGate` and the
  four lifecycle contracts have no Mainnet address; the `0xCe3f…f0FC` record is
  a fork-VM CREATE address, not a deployment. Post-deployment reads: for each
  of the three accounts `balance` (must read 22 / 315 / 315 native ETH),
  `lienETH`; the atomic token's `fullyBacked()`; the escrow's USDC; the
  layer's `lockConfirmed(lockId)` for each of the three locks.
- **Escrow release is not gated.** `UsdcEscrowLeg.release` is owner-only and
  pays only to `OWNER`, but it is not gated by the lock, the term or any debt:
  the owner can empty the escrow at any time, which makes the atomic token's
  transfers revert `BackingShort` and the layer's pull revert `PegShort`.
- **One gate lock, not three.** `ForkUsdcGorilla` is constructed with one
  `lockId` and reads `lockConfirmed` on that one lock for its own transfers.
- **Fork proof is against the legacy vault.** `FreshLockForkTest` deploys
  `EWBWhaleVaultFresh`, not `EWBWhaleVaultLifecycle`; the debt gate on `pull`
  was wired with `bridge = address(0)`.
- **Term and facility size are still the earlier figures.** The initial lock
  term is 365 days (`LOCK_TERM`), with a 730-day extension ceiling — not a
  730-day initial lock. The per-lock USDC cap is an owner-set value
  (deploy-workflow default 200,000 USDC per lock): three locks at that cap
  give 600,000 USDC, below a $1 million facility; a $1M facility needs a
  higher per-lock cap (or a total facility limit) set on the bridge.
- **Circle terms.** No APR, no funding address, no guardian and no Circle
  acceptance; no Circle USDC transfer has been read on chain. The 81 % LTV is
  the deploy workflow's default (`setLtvBps`).

No signature, deployment, transfer or approval has been made.
