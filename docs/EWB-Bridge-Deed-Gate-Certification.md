# Bridge deed gate and release certification

Status: **CI green on `be55cab` except fork-preflight (missing repository
variables); undeployed; Financial HOLD.** Nothing signed or broadcast. Do not
treat this as deployment authorization.

## Changes under review (branch `fix/erc6551-activation-gate`)

### 1. Mandatory deed gate in `EWBCreditBridge`

* `setDeedAuthority(address)` — one-time, owner-only, refused while USDC debt is
  outstanding; requires a contract whose `vault()` is this bridge's vault.
* `finance(lockId, borrower, principal)` calls `_requireDeed(lockId)` before any
  USDC moves. It fails closed on every branch:
  * `DeedAuthorityNotSet` — authority unset or codeless;
  * `DeedVaultMismatch` — authority's vault differs from the bridge vault;
  * `DeedNotEnforced` — deed hash zero or `enforced(now)` false;
  * `DeedLockMismatch(lockId)` — `enforcedFor(lockId, now)` false.
* Exact lock binding: `EWBMintingRightsAuthority.enforcedFor(lockId, minExpiry)`
  returns true only for `lockId == whaleLockId` and `enforced(minExpiry)`, and
  `enforced()` reads `vault.getLock(whaleLockId)` as active, expiry ≥ bound
  expiry, face 630 ETH, with exactly the rights #761 and #871. Any other lock or
  right set is refused.

### 2. Fail-closed USDC debt check in `EWBMintingRightsAuthority.release()`

* Release requires expiry and zero WETH debt.
* With a recorder configured, release also requires a nonzero bound lock and a
  successful staticcall to `recorder.outstandingByLock(whaleLockId)` returning
  at least 32 bytes. A missing getter, a revert or a short answer reverts
  `UsdcDebtUnreadable(lockId)`; a nonzero answer reverts `UsdcOutstanding`.
* When no recorder was ever configured (`recorder == address(0)`) the authority
  is in deed-only mode: no draw can have been recorded (`drawnWeth == 0`) and no
  WETH provider debt exists (`provider == address(0)`), so the matured
  zero-debt release succeeds. Previously release reverted forever in a
  deed-only deployment and left the vault locked past 730 days.
* `replaceRecorder(address)` lets Ballet replace a recorder only while no draw
  has been recorded (`drawnWeth == 0`) and neither provider owes WETH debt; once
  a draw is recorded the recorder is fixed. While a lock is bound, both the
  outgoing and incoming recorders must also answer
  `outstandingByLock(whaleLockId)` with a readable zero, so a seeded USDC
  obligation cannot be orphaned by the swap. This is the recovery path if a
  wired recorder is unusable before financing.
* No fallback path lets release pass while USDC principal is outstanding or
  unreadable under a configured recorder.

### 3. Funding separated from settlement

The Escrow `0x056C4FC994aA6e60212D440bEf5c4C5AEf25630D` is untouched and is not
`fundingAddress`. See `EWB-Funding-Settlement-Separation.md`.

## Tests added or adjusted

* `test/EWBCreditBridge.t.sol`: `testFinanceRevertsWithoutDeedAuthority`,
  `testFinanceRevertsWhenDeedNotEnforced`, `testFinanceRevertsWhenDeedHashEmpty`,
  `testFinanceRevertsWhenDeedLockDiffers`,
  `testSetDeedAuthorityRefusesAnotherVault`, `testSetDeedAuthorityIsOneTime`.
* `test/UnmintedDeed.t.sol`: `testReleaseBlockedByUsdcPrincipal`,
  `testReleaseFailsClosedOnRevertingRecorder`,
  `testReleaseFailsClosedOnShortAnswer`, `testEnforcedForBindsExactLockAndRights`,
  `testReleaseWithoutRecorderSucceedsWhenNoDrawRecorded`.
* `test/DeedOnlyRelease.t.sol`: exact 15-step production manifest order with
  the production deed ID (duplicate pledge refused, early unlock/release
  revert, release at maturity succeeds, vault unlock follows),
  `testProductionDeedIdDerivation`, and `replaceRecorder` before/after a draw,
  with USDC obligations on either recorder blocking a swap.
* `test/DeedOnlyProductionSequenceFork.t.sol`: the same 15-step sequence on a
  Mainnet fork against the live ERC-6551 registry, collection and oracle,
  ending in zero-debt release and vault unlock.
* `test/DeedGateMock.sol`: implements `enforcedFor` and a settable bound lock.
* `test/DualApproval.t.sol`: WETH-only recorder mocks answer
  `outstandingByLock(7) = 0`; release now reverts without that getter.

## CI results on `be55cab` (reconciled)

GitHub reported **9 checks: 7 passed, 2 failed** (an earlier summary said
"seven passed" while listing eight names; `format` is not part of the
`be55cab` check list — it ran and passed on `d59c9f6`).

Passed (7): `forge`, `foundry-unit`, `deed-hashes`, `preflight`,
`broadcast-context`, `quarantine`, `verifier-regression`.

Failed (2):
* `fork-preflight` — `APPROVED_ACTIVATION_IMPLEMENTATION` is empty
  (`FAIL_CLOSED: missing or invalid approved activation implementation`);
* `Aggregate Gate Enforcement (Unconditional)` — dependent job.

`format` passed on `d59c9f6` (the last commit that changed the formatter
workflow file); `be55cab` changes no Solidity.

## Certification checklist

| Item | Status |
| --- | --- |
| Mandatory deed enforcement | Implemented at source |
| Authority and vault matching | Implemented at source |
| Exact deed-to-lock and rights binding | Implemented (`enforcedFor`, checked in `_requireDeed`) |
| Fail-closed USDC debt release check | Implemented (`UsdcDebtUnreadable`, no fallback) |
| Foundry tests | **Green on `be55cab`**: `forge` and `foundry-unit` (isolated per-file tests) passed; `deed-hashes` passed |
| Independent bytecode hash verification | **Recomputed** from committed `.hex` at `be55cab` (SHA-256 of creation and runtime): all three deed contracts match `deed-runtime-hashes.json` and the manifest |
| Mainnet fork verification | **Blocked** — `fork-preflight` fails on unset `APPROVED_ACTIVATION_IMPLEMENTATION`; see `EWB-Fork-Preflight-Configuration.md`. Do not substitute a predicted codeless address |
| Verified funding authorization | **Open** — no named lender or USDC allowance established (Escrow 0 USDC; Ballet 1.324975 USDC); bridge undeployed, so allowance to its address cannot exist yet |
| Verified Escrow settlement compatibility | **Open** — Escrow untouched; owner is deployer EOA `0x3f32…4912`, developer is Ballet; no `approve` selector observed; 0 milestones; `contractActive()` false |
| Frozen-file policy change | **Awaiting independent approval** — see `EWB-Frozen-File-Policy-Review.md` |
| Ballet deployment signature | **Pending** — live nonce latest = pending = 714 at block 26,744,254; all deed predicted addresses still 0 code; reconfirm nonce and bytecode at signing |
| Financial activation | HOLD |

## Independent hash check (read-only, this review)

Fetched the six committed bytecode files at `be55cab` and recomputed SHA-256
over their binary contents:

| Contract | Creation bytes / SHA-256 | Runtime bytes / SHA-256 |
| --- | --- | --- |
| `EWBUnmintedDeedAccount` | 6176 / `c4088e7e…5ded` | 6144 / `0d477c83…0544` |
| `EWBMintingRightsAuthority` | 16097 / `5882dfc4…b16b` | 15593 / `962955f5…7281` |
| `EWBUnmintedRightsVault` | 4790 / `5a8663ad…943e` | 4584 / `4d6856de…2eca` |

These match `deploy/deed-runtime-hashes.json` and
`deploy/deed-only-deployment-manifest.json`. This verifies the committed
bytecode digests; it is not an independent recompilation from source.
