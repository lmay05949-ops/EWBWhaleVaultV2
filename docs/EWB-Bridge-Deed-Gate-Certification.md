# Bridge deed gate and release certification

Status: **source implemented, tests pending CI, undeployed, Financial HOLD.**
Nothing signed or broadcast. Do not treat this as deployment authorization.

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

* Release requires expiry, zero WETH debt, a configured recorder with a
  nonzero bound lock, and a successful staticcall to
  `recorder.outstandingByLock(whaleLockId)` returning at least 32 bytes.
* An unset recorder, a missing getter, a revert or a short answer reverts
  `UsdcDebtUnreadable(lockId)`; a nonzero answer reverts `UsdcOutstanding`.
* No fallback path remains that lets release pass while USDC principal is
  outstanding or unreadable.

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
  `testReleaseFailsClosedOnShortAnswer`,
  `testEnforcedForBindsExactLockAndRights`.
* `test/DeedGateMock.sol`: implements `enforcedFor` and a settable bound lock.
* `test/DualApproval.t.sol`: WETH-only recorder mocks answer
  `outstandingByLock(7) = 0`; release now reverts without that getter.

## Certification checklist

| Item | Status |
| --- | --- |
| Mandatory deed enforcement | Implemented at source |
| Authority and vault matching | Implemented at source |
| Exact deed-to-lock and rights binding | Implemented (`enforcedFor`, checked in `_requireDeed`) |
| Fail-closed USDC debt release check | Implemented (`UsdcDebtUnreadable`, no fallback) |
| Foundry tests | Pending CI on the pushed commit |
| Verified funding authorization | Open — no lender allowance established |
| Verified Escrow settlement compatibility | Open — Escrow untouched, no `approve` selector observed |
| Financial activation | HOLD |
