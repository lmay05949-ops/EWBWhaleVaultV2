# Lending loops — certification

Status: **source and unit-level certification only. Live funding and
activation remain uncertified. Financial HOLD is active.** Nothing was signed,
deployed or broadcast; no borrower drew real USDC.

## Certified lending loops

All three loops run the same eight-step credit-bridge round on
`EWBCreditBridge` (`contracts/EWBCreditBridge.sol`):

1. lock verified; 2. oracle valuation and credit limit; 3. facility USDC
confirmed; 4. USDC released to the borrower; 5. borrower obligation recorded;
6. repayment received; 7. USDC and outstanding debt reconciled; 8. next round
permitted only when the collateral and debt checks pass (no debt on the lock,
previous round reconciled, lock live, valuation within LTV).

| Loop | What it exercises | Test |
| --- | --- | --- |
| Loop 1 — lend, borrow, pay, repeat on one lock | Three consecutive rounds on one lock, each with a partial repayment, a refused early reconcile, full repayment, reconciliation and a fresh round | `testStress_LoopOneThreeRoundsOnOneLock` |
| Loop 2 — three locks interleaved | Three locks each run three rounds interleaved; every finance and every repayment is checked against aggregate accounting | `testStress_LoopTwoThreeLocksThreeRoundsInterleaved` |
| Loop 3 — default, recovery, write-off | Three locks default after term: one partly recovered then written off, one fully recovered, one fully written off; reconciliation and next-round readiness | `testStress_LoopThreeDefaultRecoveryWriteOff` |
| Hard stress — thirty chunked rounds | Three locks × ten rounds, 120 chunked repayments, invariants checked after every step | `testStress_HardThirtyRoundsWithChunkedRepayments` |
| Hard stress — default cycles | Three repeated default/recovery/write-off cycles across three locks with accumulating losses | `testStress_HardDefaultRecoveryCyclesAcrossLocks` |
| Guards | Per-lock cap, LTV limit, double financing, early reconcile, unlock/withdraw guard | `testStress_LoopGuardsHoldUnderPressure` |

Test file: `test/EWBThreeLendingLoopsStress.t.sol`. The underlying eight-step
round loop and its edge cases are also covered by `test/EWBRoundLoop.t.sol`.

Invariants checked after every step:

* per-lock outstanding debt sums to `totalOutstandingUsdc()`;
* funding-address USDC equals facility − outstanding − written off, so
  recovered/paid USDC returns to the facility and written-off USDC is a real
  loss;
* `totalPrincipalUsdc() == totalRepaidUsdc() + totalRecoveredUsdc() +
  totalWrittenOffUsdc() + totalOutstandingUsdc()`;
* a lock stays blocked from unlock/withdraw while debt stands, and a second
  finance on an open lock reverts `LockAlreadyFinanced`.

## Evidence

* `forge` workflow passed on commit `04bd4fc` (and again on `571f08e`):
  the full suite passed, including all six stress tests above.
* `foundry-unit` (isolated per-file tests and formatting) passed on the same
  commits.
* `worker-tests` (read-only deed readiness Worker mock tests and secret scan)
  passed on `04bd4fc` and runs on every worker change.
* `prepare` workflow passed on `80684cf` (18 unsigned transactions) and again
  on `fc6e089` (25 unsigned transactions, now including `EWBCreditBridge`
  deployment and its vault/oracle/USDC/deed-authority configuration). The
  result is committed in `deploy/deed-attachment-unsigned-txs.json` (bot
  commit `5a880ad`). The bridge's `fundingAddress` stays unset until a lender
  is named.
* `deed-hashes` recorded immutable bytecode ranges with the template hashes
  (`6c1da43`), so deployed runtime code can be checked against the manifest
  despite constructor immutables.
* `UnmintedRightsVault.t.sol` covers `calculateFaceValue` and a real
  vault + real deed authority + bridge draw/repay/reconcile/repeat-round path;
  `UnmintedDeed.t.sol` adds a position stress test for collateral deterioration
  (25% and 60% drops), interest accumulation, over-indebtedness and delegation
  withdrawal.

## Boundaries and what is not certified

* **Mock assets only.** The loops use `RoundMockUsdc`, `RoundMockVault` and
  `RoundMockOracle` from `test/EWBRoundLoop.t.sol` and `DeedGateMock`; no real
  USDC, no Aave position and no live lock is touched. The WETH lending-pool loop
  in EWB-Lock-Adapter is a separate contract and is not part of this
  certification.
* **Live funding is uncertified.** No named lender with 10,000 USDC and an
  allowance to the bridge has been established; the Escrow `0x056C…630D` holds
  0 USDC and shows no `approve` selector.
* **Deployment and activation are pending.** The deed attachment transactions
  are unsigned and prepared for external Ballet signing from nonce 715; the
  nonce, predicted addresses and bytecode must be re-checked at signing time.
  No transaction was broadcast.
* **Fork preflight is blocked on repository variables** (`fork-preflight` and
  its dependent aggregate gate fail on unset `APPROVED_ACTIVATION_IMPLEMENTATION`;
  see `EWB-Fork-Preflight-Configuration.md`).
* **Worker live pinned-block check** runs only when an Alchemy secret is
  configured; without it the job reports a clean skip.

## Financial status

HOLD. Lifting it requires: signed and broadcast deed attachment, the funding
lender and allowance in place, green fork-preflight and Mainnet readiness
gates, and explicit authorization.

See `EWB-Handshake-Ring-Fence.md` for how the handshake contracts are separated
from the repeatable `EWBCreditBridge` round loop and from Route One.
