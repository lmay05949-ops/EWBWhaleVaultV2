# Deep dive 2 — lifecycle vault and account lien, implemented in source

Status: **HOLD**. Source and local tests only; nothing deployed, reserved, bound,
funded, transferred or signed. This commit does not change the deploy script,
the preflight, the manifest values or the agreed allocation
(4283 → tier 1 / 22 ETH; 5919 and 6037 → tier 0 / 315 ETH; 6234 spare;
652 ETH; 81% LTV; 365-day term). Choosing to deploy this lifecycle vault
instead of `EWBWhaleVaultFresh` is still an owner decision.

Verified run: Forge **125 of 125 tests, 0 failed**, job `156502142813`
(commit `5506450`); preflight 0 failures, job `156502142523`.

## 1. One authoritative lock lifecycle

`contracts/EWBWhaleVaultLifecycle.sol` makes the lifecycle an explicit
on-chain state (`State` enum) with an event (`LockStateChanged`) on every
change:

| State | Meaning | Set by |
| --- | --- | --- |
| Reserved | right recorded with tier, face, purpose and reservation expiry; **no token ID**, no account | `reserveRight` (owner, not while paused) |
| Bound | actual NFT (held by admin wallet), its tier, fresh floor, its canonical ERC-6551 account (code + `token()` binding) and its own WETH are verified; the 365-day clock starts | `bindRight` (owner, not while paused) |
| Financed | the wired bridge reported a loan; `dueAt <= expiresAt`, due in the future | `reportFinancing` (only the wired bridge, not while paused) |
| Repaid | the claim reached 0 by repayment only (no write-off counted) | `reportRepayment` (bridge) |
| Defaulted | past `dueAt` with a claim outstanding | `recordDefault` (guardian or bridge) |
| Resolved | every part of the claim accounted for after default | `resolveLock` (guardian or bridge), refused until `claimUsdc == 0` |
| Unlocked | 365 days elapsed **and** debt resolved | `unlockMintingRights` (owner) |

A reservation is not a token-level lock: `isMintingRightLocked(tokenId)` is
false until binding, and the bridge refuses to finance an unbound reservation
(`tokenIds` empty).

## 2. The 365-day rule as a contract invariant

- At binding: `boundAt = block.timestamp; expiresAt = boundAt + LOCK_TERM`
  (`LOCK_TERM = 365 days`). The reservation's stored expiry, when non-zero,
  is only the deadline to bind (`ExpiryInPast`).
- At financing: `dueAt > block.timestamp` and `dueAt <= expiresAt`, otherwise
  `LoanDueInPast` / `LoanOutlivesCollateral`. The bridge's `finance` reports
  the loan to the vault in the same transaction and reverts
  `VaultReportFailed` if the vault refuses.
- At unlock: `block.timestamp >= expiresAt` (`LockNotElapsed`), the state is
  Repaid or Resolved, and the bridge records no outstanding USDC
  (`DebtOutstanding`). Expiry is the earliest possible release, never an
  automatic one.
- Extension: `extendLoan(lockId, newDueAt)` requires a financed loan and a
  later due date; when the new due date passes the collateral expiry, the
  collateral expiry is extended to it in the same call (`LockExpiryExtended`),
  capped at `boundAt + MAX_LOCK_TERM` (730 days, proposed parameter).

## 3. Repayment, write-off and recovery kept apart

`claimOf(lockId)` returns `principalUsdc`, `accruedUsdc`, `repaidUsdc`,
`recoveredUsdc`, `writtenOffUsdc`, `excessUsdc`, `claimUsdc`, `loanId`,
`dueAt`; `claimUsdc = principal + accrued − repaid − recovered − writtenOff`.

- `reportRepayment` (bridge, state Financed): only repayment; reaching 0 sets
  Repaid. A repeated repayment after Repaid reverts `LockNotInState` — no
  double credit.
- `reportAccrual` (bridge): interest and fees add to the claim, never to
  principal.
- `recordRecovery(lockId, amount, recoveryRef)` (guardian or bridge, state
  Defaulted): replay-protected by `recoveryRefs` (`DuplicateRecoveryRef`);
  below the claim leaves the residual claim outstanding; above the claim
  records the excess in `excessUsdc` and emits `ExcessRecovery` (an explicit
  distribution rule; no transfer is made by the vault here).
- `recordWriteOff` (guardian or bridge, state Defaulted): a recognised loss —
  it reduces the claim, **does not set Repaid** and does not release
  collateral (the state stays Defaulted until `resolveLock`).
- `resolveLock` (guardian or bridge): only when `claimUsdc == 0`.
- The bridge reports from `finance`, `repay`/`repayFor` (as recovery after a
  default, with `keccak256(loanId, outstandingBefore, amount)` as the unique
  reference), `markDefault` and `writeOff` (write-off then resolve), detected
  through the vault's `LOCK_TERM()` getter. Its existing 40 unit tests use a
  vault mock without `LOCK_TERM()` and its legacy path is unchanged.

## 4. ERC-6551 collateral boundary

`contracts/EWBTokenBoundAccount.sol` adds an optional lender lien (additive;
the existing behaviour with no lien is unchanged):

- `setLien(controller, wethAmount)` — once, by the current token holder; the
  amount must be present then and non-zero. The lien is stored in the account,
  **not with the holder**, so a transfer of the NFT neither erases nor resets
  it.
- While the lien is set, `execute` reverts `LienProtected` if the account's
  WETH balance would fall below `lienWETH`, for any holder — including the
  new holder after a transfer.
- Only the lien controller (the lifecycle vault) may `releaseLien` or
  `claimLien` (one call from the account, for example its WETH `transfer` to
  the lender), both clearing the lien.
- The lifecycle vault ties its lock to the token ID, not the holder: a transfer
  does not erase or reset the lock and cannot release collateral; at unlock
  after Repaid the account must still hold its own WETH (`BackingMoved`), and
  the lien must be released in either path (`LienStillSet`). The vault exposes
  `releaseAccountLien` (owner) and `claimAccountLien` (guardian or bridge) —
  the latter calls the account's own `claimLien`.

## 5. Administrative safeguards

- Operational role `OWNER` (the agreed administrator constant): configuration,
  reserve, bind, tiers, unlock, pause/unpause, guardian appointment, lien
  release.
- Emergency role `guardian` (starts as the same administrator; `setGuardian`
  is owner-only, non-zero and emits `GuardianSet`, so no new privileged
  address is assumed): record default, recovery, write-off, resolve,
  extension, pause. A separate guardian address remains an owner decision.
- `pause` (owner or guardian) stops only **new risk** — `reserveRight`,
  `bindRight` and `reportFinancing`. Repayment, accrual, default, recovery,
  write-off, resolve, extension and unlock still work while paused. There is
  no pause or emergency path that bypasses a debt or lock check.
- Every state change emits an event; `nonReentrant` guards the token and
  asset movements (`bindRight`, `unlockMintingRights`, account `execute`,
  `claimLien`, `setLien`).

## 6. Test matrix (test/EWBLifecycle.t.sol, 12 tests)

| Adviser scenario | Expected | Test |
| --- | --- | --- |
| Administrator attempts early unlock after full repay | Revert `LockNotElapsed`, then unlock at 365 days | `testEarlyUnlockRevertsAndUnlockAfter365Days` |
| Loan due date beyond collateral expiry | Revert `LoanOutlivesCollateral` / bridge `VaultReportFailed` | `testFinanceRefusesDueBeyondCollateralExpiry` |
| Loan extended beyond original expiry | Collateral expiry extended with it; max term enforced | `testExtensionExtendsCollateralExpirySafely` |
| NFT transferred during active debt | Lock stays active; claim unchanged; unlock still by the owner | `testNftTransferDuringDebtLeavesLockActive` |
| ERC-6551 account absent or wrong binding | Revert `AccountNotDeployed` / `AccountNotBound` | `testBindingRequiresDeployedAndBoundAccount` |
| Account backing short of face | Revert `BackingMoved` | `testBindingRefusesShortBacking` |
| Recovery less than debt | Residual claim remains; resolve and unlock refused | `testRecoveryBelowDebtLeavesResidualClaim` |
| Recovery exceeds debt | Excess recorded in `excessUsdc` (`ExcessRecovery`); claim 0 | `testRecoveryAboveDebtRecordsExcess` |
| Write-off treated as repayment | State stays Defaulted; unlock only after resolve | `testWriteOffIsNotRepaymentAndUnlocksOnlyAfterResolve` |
| Pause during an open loan | New risk blocked; repayment and unlock still work | `testPauseBlocksNewRiskOnly` |
| Repeated repayment / liquidation | No double credit; duplicate default refused; duplicate recovery ref refused | `testRepeatedRepaymentLiquidationAndUnauthorizedWriteOff` |
| Unauthorized operator write-off | Revert `NotGuardian` | `testRepeatedRepaymentLiquidationAndUnauthorizedWriteOff` |
| WETH withdrawn during active debt / NFT transfer | Revert `LienProtected`; lender claims the lien | `testAccountLienKeepsWethForTheLender` |

## 7. What is not done

- Not deployed: the lifecycle vault, the updated account implementation (its
  creation bytecode hash is now
  `d5e91c73a5cd81d1e7cf8b8b1d495328332e142e33d8a974788b076aeab1f449`,
  changed from `7f45c44d…02ac6` by the lien addition), the oracle and the
  bridge are source only.
- The deploy script (`script/DeployFresh.s.sol`) still deploys
  `EWBWhaleVaultFresh` and sets no account liens and no bridge reporting;
  deploying the lifecycle vault instead needs owner approval and script
  updates.
- The 730-day extension cap, the guardian separation and the excess
  distribution rule are proposed parameters/policies for owner confirmation.
- No mainnet fork run was made for the lifecycle vault; the fork tests of the
  earlier contracts still pass (3/3).
- No deployment, reservation, account, WETH, tier, binding or unlock call has
  been made on chain; no token ID is touched (636 and 640 remain excluded).
