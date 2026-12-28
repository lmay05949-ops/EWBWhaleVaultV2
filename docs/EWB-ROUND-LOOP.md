# EWB round loop — eight-step USDC round with on-chain debt accounting

Status: source and tests only; financial HOLD. Nothing is signed, broadcast or
sent, no live contract is changed, and Aave is not read by the loop.

## What was added

`contracts/EWBCreditBridge.sol` now records every funding as a **round** with an
on-chain obligation and a reconciliation step, so the eight steps of the loop run
in one order and the next round is permitted only when the collateral and debt
checks pass:

| Step | What the bridge does | Where |
| --- | --- | --- |
| 1 | Verify the lock in the vault (active, tokens, face, not expired) | `verifyLock(lockId)` view and inside `finance` |
| 2 | Verify the oracle valuation and the LTV credit limit | `verifyLock(lockId)` view and inside `finance` |
| 3 | Confirm the facility's USDC balance at `fundingAddress` | `facilityUsdc()` view and inside `finance` |
| 4 | Release the approved USDC to the borrower | `finance` (`USDC.transferFrom(fundingAddress, borrower, principalUsdc)`) |
| 5 | Record the borrower obligation on chain | `Loan` record plus the `Round` record (`roundCount`, `getRound`) |
| 6 | Receive repayment (or recovery / write-off on default) | `repay`, `repayFor`, `writeOff` |
| 7 | Reconcile USDC and outstanding debt | `reconcileRound(roundId)` (owner-only, closed rounds only); a new round reconciles the previous one first |
| 8 | Permit another round only when checks pass | `nextRoundAllowed(lockId)` view; `finance` refuses while debt stands or the lock/valuation fails |

New state: `roundCount`, `roundsByLock`, `lastRoundByLock`, private `_rounds`.
New views: `verifyLock`, `facilityUsdc`, `nextRoundAllowed`, `roundState`,
`roundProgress` (the eight steps as a `bool[8]`), and the round record in three
parts — `getRound` (identity, principal, opened time, state),
`getRoundValuation` (face, floor, ETH/USD, credit limit, facility balance read
before the release) and `getRoundReconciliation` (reconcile time, facility USDC
and total outstanding at reconcile — split to stay inside the compiler's stack
limit). New events: `RoundOpened`, `RoundReconciled`. New errors:
`RoundNotFound`, `RoundAlreadyReconciled`, `RoundNotClosed`,
`RoundDebtOutstanding`.

The 315 ETH face stays a recorded valuation: the bridge moves no ETH, no NFT and
no collateral, and nothing here treats the face as redeemable ETH.

## Read-only round page

`round/index.html`: reads one deployed bridge at one pinned Mainnet block, shows
the eight steps for every round (`getRound`, `getRoundValuation`,
`getRoundReconciliation`, `roundProgress`, `roundState`) and the live checks
(`verifyLock`, `facilityUsdc`, `nextRoundAllowed`, `outstandingByLock`,
`canUnlock`). No wallet, no approval, no signature; every read is listed with
its contract, selector and raw return; a failed read prints `Unavailable`.

## Tests

`test/EWBRoundLoop.t.sol`.

Unit tests (mocks, no network):

- `testRoundLoopEightStepsInOrder` — steps 1–5 on finance, step 6 on part and full repayment, step 7 on reconcile, step 8 after reconcile; unlock guard passes only when debt is zero.
- `testDoubleFinancingRefused` — a second finance while the round is open reverts `LockAlreadyFinanced`.
- `testPartRepaymentBlocksNextRoundUntilReconciled` — partial debt blocks the next round and `reconcileRound` reverts `RoundNotClosed`.
- `testDefaultAndSeizureWriteOffClosesTheRound` — default only after due, owner-only; the seizure write-off clears the debt, reconciles the round and permits the next round.
- `testUnlockAndWithdrawRestrictedWhileDebtStands` — `beforeUnlock` / `beforeWithdraw` revert `DebtOutstanding` while debt stands; `canUnlock` true after full repayment.
- `testNextRoundOnlyWhenCollateralAndDebtChecksPass` — stale oracle, then inactive lock, each block the next round; restoring them opens round 2 and reconciles round 1.
- `testReconcileRoundIsOwnerOnlyAndOnce` — owner-only, once, and unknown round reverts.

Mainnet fork test (runs when `FORK_RPC_URL` or `MAINNET_RPC_URL` is set;
otherwise returns):

- `testForkRoundLoopAgainstLiveOracle` — at the fork block it reads the live
  `EWBGorillaOracle` `0x5a82A37899219F58cBD21d7F1873554eb5A21bEe` (floor and
  ETH/USD), reads the live EWB NFT and USDC code, deploys the bridge, vault and
  USDC mocks on the fork, and runs a full round against the live valuation:
  finance (steps 1–5), part and full repayment (step 6), reconcile (step 7), then
  a second round (step 8). The workflow prints the pinned fork block
  (`FORK_BLOCK_NUMBER`) in the job log and the test writes
  `round-loop-fork-result.json` for the run.

### Fork run record

| Field | Value |
| --- | --- |
| Fork run | GitHub Actions run 52223767463, job 161495521221, branch `feat/round-loop` (commit `3ff1631`) |
| Block | **26,726,405** (the workflow pins the fork at latest − 10; `FORK_BLOCK_NUMBER: 26726405` in the run log) |
| Test | `testForkRoundLoopAgainstLiveOracle` — PASS (1 passed, 0 failed) |
| Unit tests | 7 of 7 PASS in `EWBRoundLoopTest`; full suite 156 passed, 0 failed, 3 skipped (159 total) |
| Oracle read | live `EWBGorillaOracle` floor and ETH/USD on the fork, face set to the live floor |
| USDC | mock USDC on the fork, real USDC contract checked for code only |
| Result | PASS (fork-only simulation; nothing signed or sent) |
| Earlier passing run | run 52223267068, job 161493927168, commit `c19e210`, block 26,726,384 |

### What is not covered

- No live vault lock is read: the verified vault `0x7048…07529` has
  `lockCount` 0 and the clone `0x7B9f…9A08` lock 2 is not wired to this bridge,
  so the fork run uses a mock vault.
- USDC is a mock on the fork; the real USDC contract is only checked for code.
- The live oracle's manual floor was moved into its freshness window on the fork
  (`vm.warp`), because the manual floor on Mainnet is older than its 7-day
  `manualFloorMaxAge`.
- The bridge is source only: no deployment is claimed and no live USDC moves.
- Aave is not read by this loop.
