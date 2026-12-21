# Atomic route verification — 652 ETH lock to USDC, no WETH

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
| Backing target | 22 + 315 + 315 ETH, segregated (one ERC-6551 account per right) |
| Duration | 365 days |
| Settlement currency | USDC |
| Beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Borrowing | Deferred |

## 2. What the sources support

- **Beneficiary.** `ForkUsdcGorilla` mints its whole fixed supply to `OWNER =
  0xc82A…46cf` (`ForkUsdcGorilla.sol` constructor), `AtomicErc6551Token` mints
  its whole supply to the same `OWNER`, and `UsdcEscrowLeg.release` sends USDC
  only to `OWNER`. Matches.
- **USDC settlement, no WETH debt.** `AtomicErc6551Token` is 1:1 USDC-backed:
  supply = `USDC.balanceOf(backingAddress) * 1e12`, `fullyBacked()` read on
  every transfer. `ForkUsdcGorilla` supply = `UsdcEscrowLeg.usdcBalance() *
  1e12` (18 decimals, 1 unit = 1 USDC), and every `transfer`/`transferFrom`
  reverts unless the escrow covers the whole supply, the chosen lock reads
  confirmed, and the atomic token's `fullyBacked()` is true.
  `SelectiveLayerPull.pull` re-reads the USDC decimals (must be 6), the atomic
  token's `fullyBacked()`, the USDC ceiling at the atomic token's backing
  address and the escrow balance. No WETH debt is opened anywhere on this
  route; the layer's bridge read is skipped when no bridge is wired
  (borrowing deferred).
- **652 ETH face across three fresh rights.** The vault tier table prices tier
  0 at 315 ETH and tier 1 at 22 ETH; 315 + 315 + 22 = 652 ETH. The layer
  checks each recorded token's face from the vault's `calculateFaceValue`
  against that token's own tier floor within 500 bps, refuses 636 and 640, and
  refuses a token that is not locked or has no tier. `SelectiveLayerPull` now
  allows **three** slices (`MAX_TRANCHES = 3`, previously 2 — the old two-lock
  630 ETH design).
- **Backing 22 / 315 / 315, segregated.** The vault's bind checks the right's
  own ERC-6551 account balance against its own face (`WETH.balanceOf(account)
  >= face` at the token contract `0xC02a…6Cc2`, the code's backing read) — one
  account never backs another right. The account's lien keeps that balance in
  place while a debt stands; the vault releases the lien only in Bound, Repaid
  or Resolved and refuses it in Financed or Defaulted.
- **365 days.** `EWBWhaleVaultLifecycle.LOCK_TERM = 365 days`, fixed at
  binding (`expiresAt = boundAt + LOCK_TERM`). The layer's gate refuses an
  expired lock (`block.timestamp >= expiresAt`), so slicing stops at 365 days
  unless the loan is extended within the 730-day ceiling. A Bound right that is
  never borrowed can now be unlocked after 365 days without a loan.
- **No WETH in the commercial terms.** The agreement states an ETH lock (22 /
  315 / 315 ETH; 652 ETH face) against a USDC-only credit. The only WETH in
  the path is the vault contract's own backing read named above.

## 3. Mismatches found and fixed in source

1. **Three slices, not two.** `SelectiveLayerPull.MAX_TRANCHES` was 2 with
   docs naming "the two fresh locks" (630 ETH). A third right would have
   reverted `AboveTrancheCount(lockId, 2, 2)`. Set to 3; docs and the fork test
   now use three rights (9332 and 9246 at 315 ETH, 8949 at 22 ETH: 652 ETH)
   and refuse a fourth slice.
2. **The layer read `lockLiquidated(lockId)` on the vault, and
   `EWBWhaleVaultLifecycle` did not answer it.** The layer's constructor and
   `lockConfirmed` call it; against the deploy-target vault every such call
   would have reverted. Added a read-only `lockLiquidated(uint256)` to
   `EWBWhaleVaultLifecycle`: true for Defaulted or Resolved (the vault has no
   separate liquidation flag; default is the seizure state and Resolved is
   only reached from Defaulted).

## 4. Verified run (Cloud Build preview, source at these commits)

- `FreshLockForkTest` 6 passed, 0 failed, including `testForkA2CherryPickPull`
  with the three fresh rights (652 ETH face), three slices pulled, a fourth
  refused, and the pull refused with the escrow emptied.
- `EWBLifecycleTest` 17 passed, 0 failed (including the no-borrowing unlock
  and the lien-release guard).
- `SelectiveLayerPullForkTest` 3 passed, 0 failed.
- Full preview run 75 passed, 0 failed, at fork block 26679966 (latest block,
  not pinned).

## 5. Still requiring on-chain verification

- **Nothing is deployed.** `AtomicErc6551Token`, `UsdcEscrowLeg`,
  `SelectiveLayerPull`, `ForkUsdcGorilla`, `CircleMintSettlementGate` and the
  four lifecycle contracts have no Mainnet address. Fork-VM CREATE addresses
  are not deployment addresses; the `ForkUsdcGorilla` fork-VM address was
  never captured.
- **Actual backing.** No ETH balance, no USDC balance at an escrow and no
  supply exists yet. The only USDC read at the wallet is 1.324975 USDC
  (block 26677719). After deployment, read for each of the three accounts:
  the backing balance at the account (must read 22 / 315 / 315), the atomic
  token's `fullyBacked()`, the escrow's USDC, and the layer's
  `lockConfirmed(lockId)` for each of the three locks.
- **Enforceable escrow protection.** `UsdcEscrowLeg.release` is owner-only
  and pays only to `OWNER`, but it is **not gated by the lock, the 365-day
  term, any debt or any expiry** — the owner can empty the escrow at any time,
  which makes the atomic token's transfers revert `BackingShort` and the
  layer's pull revert `PegShort`. Protection is against third parties only;
  nothing enforces that the escrow stays funded for 365 days.
- **One gate lock, not three.** `ForkUsdcGorilla` is constructed with one
  `lockId` and reads `lockConfirmed` on that one lock for its own transfers;
  the layer checks the lock being pulled. No contract requires the three
  locks to exist together or caps the three rights at 652 ETH in one read
  (the layer's slice count is the only three-right bound).
- **Fork proof is against the other vault.** `FreshLockForkTest` deploys
  `EWBWhaleVaultFresh`, not the deploy-target `EWBWhaleVaultLifecycle`; the
  Atomic route has not been fork-run against the lifecycle vault. The debt
  gate on `pull` was wired with `bridge = address(0)` in the fork run.
- **Circle terms.** No APR, no funding address, no guardian and no Circle
  acceptance; no Circle USDC transfer has been read on chain. The 81 % LTV is
  the deploy workflow's default (`setLtvBps`), not a constant; it is not part
  of this route's reads unless a bridge is wired.

No signature, deployment, transfer or approval has been made.
