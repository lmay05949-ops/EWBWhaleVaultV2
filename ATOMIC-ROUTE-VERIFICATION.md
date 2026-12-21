# Atomic route verification — 652 native ETH lock to USDC

Read-only check against the repository sources, 2026-12-21. Nothing is signed,
deployed, transferred or approved. The route is the Atomic Token
(`AtomicErc6551Token`) with the layer token (`ForkUsdcGorilla`) on top of the
USDC escrow leg (`UsdcEscrowLeg`) and the selective layer
(`SelectiveLayerPull`), gated on the vault's locks and read by
`CircleMintSettlementGate`.

## 1. The agreed configuration — Option A (default-only enforcement)

| Term | Agreed |
| --- | --- |
| Route | Atomic Token (`ForkUsdcGorilla`) |
| Deed rights | 9332, 9246, 8949 |
| Lock-up | 652 ETH face value |
| Backing target | 22 + 315 + 315 native ETH, segregated (one ERC-6551 account per right) |
| Initial lock | 730 days |
| Requested facility | 1,000,000 USDC |
| Liquidation trigger | verified overdue financing default only (no price trigger) |
| Settlement currency | USDC only |
| Beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Borrowing | Deferred |

## 2. What the sources support

- **Beneficiary.** `ForkUsdcGorilla` mints its whole fixed supply to `OWNER =
  0xc82A…46cf` (`ForkUsdcGorilla.sol` constructor), `AtomicErc6551Token` mints
  its whole supply to the same `OWNER`, and `UsdcEscrowLeg.release` sends USDC
  only to `OWNER`. A claim of the account lien is also paid only to `OWNER`.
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
  (must be 6), `fullyBacked()`, the USDC ceiling and the escrow balance. The
  escrow USDC is the Atomic reserve and is not used for unrelated debt
  recovery. No token debt is opened anywhere on this route.
- **652 ETH face across three fresh rights.** The vault tier table prices tier
  0 at 315 ETH and tier 1 at 22 ETH; 315 + 315 + 22 = 652 ETH. The layer
  checks each recorded token's face from the vault's `calculateFaceValue`
  against that token's own tier floor within 500 bps, refuses 636 and 640, and
  refuses a token that is not locked or has no tier. `SelectiveLayerPull`
  allows **three** slices (`MAX_TRANCHES = 3`).
- **730-day term, capped maturity.** `LOCK_TERM = 730 days`; `MAX_LOCK_TERM =
  1,095 days` (365 days of extension room). The bridge's `finance` sets
  `dueAt = min(now + termSeconds, expiresAt)`, so a financing after binding
  never outlives the collateral; the vault's `reportFinancing` still refuses
  `dueAt > expiresAt`. A Bound right that is never borrowed unlocks after the
  term (after its lien is released); the vault releases that lien only in
  Bound, Repaid or Resolved.
- **Option A — default-only enforcement.** The lock becomes `Defaulted` only
  through the vault's `recordDefault`, which now accepts only the wired bridge
  (`onlyBridge`: the owner's `markDefault` on the bridge, after `dueAt`, when a
  claim remains) — the guardian can no longer record a default on its own. No
  price-based or expiry-based trigger exists.
- **Recovery limits.** `claimAccountLien` (guardian or bridge, in Defaulted)
  pays only `OWNER`, only a non-zero value no more than the recorded lien and
  no more than the outstanding claim valued at the vault's oracle ETH/USD price
  (a stale read reverts). The account's `claimLien` itself refuses a zero
  recipient, a zero value or a value above the recorded lien; any ETH above the
  lien (the surplus) stays in the account for the holder.

## 3. Mismatches found and fixed in source

1. **Three slices, not two** (`SelectiveLayerPull.MAX_TRANCHES = 3`; fork test
   uses 22 / 315 / 315 = 652 ETH and refuses a fourth slice).
2. **`lockLiquidated` added to the lifecycle vault** (true for Defaulted or
   Resolved).
3. **Native ETH, not a wrapped token** (vault reads `account.balance`; account
   lien is `lienETH` on `address(this).balance`).
4. **Claim limits**: value ≤ lien, value ≤ obligation at the oracle price,
   recipient = `OWNER` only; surplus stays in the account.
5. **Bridge-recorded default only**: `recordDefault` is `onlyBridge`.
6. **730-day term with capped maturity**: `LOCK_TERM = 730 days`,
   `MAX_LOCK_TERM = 1,095 days`; bridge `dueAt` capped at `expiresAt`; the
   deploy script's `LOCK_TERM_SECONDS` is 730 days.
7. **Reserve-protected escrow release**: `UsdcEscrowLeg` now links once to
   the Atomic token (`setBackingToken`, owner-only; a release reverts
   `BackingTokenNotSet` until then) and reads `reserveUsdc()` from the
   token's `totalSupply()` (rounded up at 1 unit = 1 USDC); `release` reverts
   `ReserveProtected` if the remaining USDC would fall below that reserve.
   Only the surplus above the reserve can be released, so the USDC backing
   the outstanding tokens cannot be withdrawn.

## 4. The $1,000,000 allocation

At the 81 % LTV and the minimum theoretical reference price of about
$1,893.51 per ETH:

| Token | ETH face | Proposed USDC allocation |
| --- | --- | --- |
| 9332 | 315 | $483,128.83 |
| 9246 | 315 | $483,128.83 |
| 8949 | 22 | $33,742.34 |
| Total | 652 | $1,000,000.00 |

A uniform per-lock ceiling of at least 483,128.84 USDC covers a proportional
split (the 200,000 USDC default is insufficient); it is owner-set on the bridge
(`setMaxPerLockUsdc`).

## 5. Verified run (Cloud Build preview, source at these commits)

- `EWBLifecycleTest` 19 passed, 0 failed, including
  `testAccountLienKeepsEthForTheLender`, `testClaimLimitedToObligationAndOwner`,
  `testClaimLimitedToRecordedLien`, `testFinanceCapsMaturityAtCollateralExpiry`
  and `testEarlyUnlockRevertsAndUnlockAfterTerm`.
- `FreshLockForkTest` 6 passed, 0 failed.
- `SelectiveLayerPullForkTest` 3 passed, 0 failed.
- `ThreeRightSharedEscrowTest` 49 passed, 0 failed.
- Full preview run 77 passed, 0 failed, at fork block 26680377 (latest block,
  not pinned).

## 6. Still open / still requiring on-chain verification

- **Nothing is deployed.** `AtomicErc6551Token`, `UsdcEscrowLeg`,
  `SelectiveLayerPull`, `ForkUsdcGorilla`, `CircleMintSettlementGate` and the
  four lifecycle contracts have no Mainnet address; the `0xCe3f…f0FC` record is
  a fork-VM CREATE address, not a deployment. Post-deployment reads: for each
  of the three accounts `balance` (must read 22 / 315 / 315 native ETH),
  `lienETH`; the atomic token's `fullyBacked()`; the escrow's USDC; the
  layer's `lockConfirmed(lockId)` for each of the three locks.
- **Constructor prerequisites (excluded from a deployment-only scope).**
  `AtomicErc6551Token` reverts `ZeroSupply` when the escrow's USDC reads zero
  and fixes its whole supply from that read (6-dec USDC × 1e12);
  `ForkUsdcGorilla` reverts `ZeroAmount` on an empty escrow and
  `LockNotConfirmed` unless `SelectiveLayerPull.lockConfirmed(lockId)` is true
  (a bound lock on the vault, with its ERC-6551 account and native ETH, and
  the oracle floor within ±5 %). `SelectiveLayerPull` reverts unless the
  vault's `oracle()` and the token's `USDC()` match; every constructor checks
  `msg.sender == OWNER`.
- **Compiler.** solc 0.8.19, optimizer 200, `evm_version = paris`, `via_ir =
  false` (solc 0.8.19 supports up to Paris; Cancun needs 0.8.24). The
  manifest's bytecode hashes predate the fix and the current sources.
- **Escrow release is reserve-protected, not lock-gated.** `UsdcEscrowLeg.release`
  is owner-only to `OWNER` and reverts `ReserveProtected` when the remaining
  USDC would fall below the Atomic token's reserve (`reserveUsdc()`, from the
  token's `totalSupply()`); the link must be set first (`setBackingToken`,
  one-time by the owner; release reverts `BackingTokenNotSet` before it). The
  escrow itself reads no lock, term or bridge debt — the reserve is what it
  protects. Its reserve must be established by a USDC transfer to the escrow
  before `AtomicErc6551Token` is deployed (the token fixes its supply from
  that read).
- **One gate lock, not three.** `ForkUsdcGorilla` is constructed with one
  `lockId` and reads `lockConfirmed` on that one lock for its own transfers.
- **Fork proof is against the legacy vault.** `FreshLockForkTest` deploys
  `EWBWhaleVaultFresh`, not `EWBWhaleVaultLifecycle`; the debt gate on `pull`
  was wired with `bridge = address(0)`.
- **Circle terms.** No APR, no funding address, no guardian and no Circle
  acceptance; no Circle USDC transfer has been read on chain. Circle's
  published borrowing terms lend and liquidate through third-party protocols;
  a direct bilateral arrangement needs Circle's separate acceptance. The 81 %
  LTV is the deploy workflow's default (`setLtvBps`).
- **Agreed recovery costs** have no contract constant; the claim is capped at
  the outstanding obligation only.

No signature, deployment, transfer or approval has been made.
