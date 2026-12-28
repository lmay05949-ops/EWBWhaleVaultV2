# ERC-6551 drawdown and lien enforcement hardening

Status: **HOLD.** Source, tests and read-only verification only. Nothing is
signed, deployed, funded, merged or broadcast. `PUBLISH_BATCH=false`,
`FINANCIAL_STATUS=HOLD`, `CLAIM_LIEN=FAIL_CLOSED`; existing WhaleVault
deployments, Ballet custody and frozen rights 636 and 640 are unchanged.

## 1. Proposed delegatee verification — `0x2E4C…2738D`

Read at Ethereum Mainnet block **26,728,949** (latest state, chain 1). No
transaction was sent. The read is live; the gate is `scripts/verify-delegatee-runtime.py`
(pinned and latest runtime, ABI, access controls, Aave delegation).

| Check | Result |
| --- | --- |
| Code | 8,069 bytes |
| Code keccak256 | `0xb38cb7608c88db044069f0c9c58ea3f681075de885f601c49bad82cc7d786dab` |
| Code SHA-256 (0x-text digest) | `cdbe5d7e0b12bb802dc88e814797c9883752133cde5447759ae9a03cccbf3dce` |
| Verified contract name | `EWBMintingRightsVault` (Blockscout verified source) |
| `owner()` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (Ballet) |
| `whaleVault()` | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` (WhaleVault V1) |
| `paused()` | `false` |
| `deltaVault()` | `0xb4145e014A8338531f136FE73ECFed0dd452BA57` (EWB credit bridge) |
| `USDC()` / `AAVE_V3_POOL()` | `0xA0b8…eB48` / `0x8787…A4E2` |
| Access control | `owner` is immutable Ballet; `borrowUSDC`, `repayUSDC`, `autoRepay`, admin calls are owner-gated in the verified source |
| `POOL()`, `recipient()`, `USDC_DEBT()`, `borrowCap()`, `totalOutstanding()`, `outstanding(address)`, `borrowFor(address,uint256)` | **absent** — each selector reverts |
| Aave `borrowAllowance(Ballet, 0x2E4C…)` | 10,000 USDC (`10000000000`) |
| Aave `borrowAllowance(#5919 account, 0x2E4C…)` | 0 |
| Aave account data for `0x2E4C…`, Ballet and the predicted #5919 account | collateral 0, debt 0, available 0 |

**Verdict: not a drawdown delegatee — fail closed.** `0x2E4C…2738D` is the
existing `EWBMintingRightsVault`. Its `borrowUSDC` calls
`Pool.borrow(..., address(this))`, so it borrows against its own Aave account
and never uses a delegation from the ERC-6551 account. Its ABI has none of the
`EWBDrawdownDelegatee` getters (`POOL`, `recipient`, `USDC_DEBT`, `borrowCap`,
`totalOutstanding`, `outstanding`, `borrowFor`). The live 10,000 USDC delegation
is from Ballet, not from the #5919 account, and no 20,000 USDC delegation exists
from the settlement account.

## 2. Facility cap retired: 500,000 USDC → 20,000 USDC maximum

- `EWBTwoRightDeedBinding.FACILITY_CAP_USDC = 20_000e6` and
  `EWBDeedCreditHandshake.FACILITY_CAP = 20_000e6` (and their
  `deed-credit-handshake/contracts/` copies) replace the 500,000 USDC cap.
- `EWBDrawdownDelegatee`, `EWBAtomicDrawdownDelegatee` and
  `EWBAtomicDrawdownDelegateeV2` default `borrowCap` to 20,000 USDC and expose
  `MAX_AGGREGATE_OUTSTANDING_USDC = 20_000e6`. `setBorrowCap` cannot raise the
  cap above 20,000 USDC (`BorrowCapAboveMaximum`); repeated borrowing is bounded
  by `totalOutstanding + amount <= borrowCap`, and repayment restores only the
  repaid amount.
- The review spec and tracked unsigned payload use `20000000000` (20,000 USDC)
  as both the facility value and the single delegation cap.

## 3. 730-day expiry and secured-debt enforcement

`EWBWhaleVaultFresh.unlockMintingRights` now:

1. refuses before `lock.expiresAt` with `LockNotExpired(lockId, expiresAt)`
   (a zero expiry is indefinite and never elapses);
2. after maturity, refuses while the credit bridge records outstanding debt for
   the lock with `DebtOutstanding(lockId, debt)`;
3. keeps `onlyOwner`, bridge-failure surfacing and frozen IDs 636 and 640
   excluded.

The deployed WhaleVault V2 clone `/` V1 are not modified.

## 4. Tests and gates

- `test/ThreeRightsRemediation.t.sol`: premature unlock, zero-expiry, unauthorized
  unlock, maturity with secured debt, frozen 636/640 exclusion.
- `test/EWBFinanceIntegration.t.sol`: unlock only after recorded expiry with zero
  debt.
- `test/EWBDrawdownDelegatee.t.sol`: 20,000 USDC default/hard cap, owner cannot
  raise above the ceiling, repeated borrowing and partial repayment accounting.
- `test/EWBLienSafetyFork.t.sol`: lender recovery and lien allowances unchanged.
- `test/PR31ActivationForkGate.t.sol`: activation draw uses the 20,000 USDC
  aggregate cap.
- `.github/workflows/erc6551-activation-gate-ci.yml`: adds an independent
  delegatee verification step before activation, non-fork expiry/cap regression,
  and an authenticated Mainnet fork drawdown/lien hardening regression. The fork
  gate stays fail-closed until the approved implementation runtime, delegatee
  runtime digest, delegation and approval SHA variables are supplied.

## Still required before activation

Deploy the certified `EWBTokenBoundAccount` implementation and the three
accounts (#5919, #761, #871), deploy an ABI-matching drawdown delegatee with
`owner == Ballet`, `recipient == Ballet`, `borrowCap == 20_000e6`, fund the #5919
account with its own WETH, set the explicit non-owner lien controller and lien,
and establish the 20,000 USDC Aave delegation from the #5919 account to that
delegatee. Then set the repository variables and run the authenticated fork gate.
