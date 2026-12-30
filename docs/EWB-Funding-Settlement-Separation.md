# Funding separated from settlement

The existing USDC Escrow is kept **untouched**. It is not the lender and not the
`fundingAddress` of `EWBCreditBridge`: funding and settlement are two separate
roles.

| Component | Role | Status |
| --- | --- | --- |
| Funded lender | Holds the USDC balance and has authorized an allowance to `EWBCreditBridge` | **Open** — no lender/allowance established yet |
| `EWBCreditBridge` | Mandatory deed gate (exact lock binding) and on-chain debt accounting; pulls USDC with `transferFrom(fundingAddress, borrower, principal)` | Implemented at source; undeployed |
| Existing USDC Escrow `0x056C4FC994aA6e60212D440bEf5c4C5AEf25630D` | Conditional settlement leg only, subject to compatibility | **Incompatible as `fundingAddress` as currently designed** |
| Ballet (`0xc82A…46cf`) | Sole controller: owns the authority and the deed vault, approves the deed, releases only after expiry and full repayment | Source ready; undeployed |

Flow: funded lender USDC + allowance → `EWBCreditBridge.finance(lockId, borrower,
principal)` (checks the enforced deed bound to the exact lock, then
`transferFrom(FUNDING, borrower, principal)` and records the debt) → repayment
`repay`/`repayFor` back to `fundingAddress` → release by Ballet only when
expiry is reached, WETH debt is zero, and `outstandingByLock(lockId)` reads zero.

## Why the Escrow cannot be the funding address unchanged

`EWBCreditBridge` moves USDC with `USDC.transferFrom(fundingAddress, borrower,
amount)`, so `fundingAddress` must have approved the bridge.

Live reads of the Escrow (`0x056C4FC994aA6e60212D440bEf5c4C5AEf25630D`, block
26,744,254, Mainnet):

* 7,347 bytes of deployed code; unverified on Sourcify. Created by
  `0x3f32024e79c7896AE86d49073A1ae1DB8cf64912` (nonce 24, 2026-07-05).
* Constructor arguments in the creation input: `developer = Ballet
  0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, `paymentToken = USDC
  0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`. The constructor sets
  `owner = msg.sender`, so **`owner()` is the deployer EOA `0x3f32…4912`, not
  Ballet**; `developer()` is Ballet.
* Live values: `milestoneCount()` 0, `contractActive()` false, `getBalance()` 0,
  `totalFunded()` 0, `totalReleased()` 0, `getStatus()` all zero words.
* Selectors present include `milestoneCount()`, `getMilestone(uint256)`,
  `paymentToken()`, `getBalance()`, `ownerConfirm()`, `owner()`,
  `updateDeveloper(address)`, `totalFunded()`, `totalReleased()`,
  `milestones(uint256)`, `refundOwner()`, `contractActive()`, `getStatus()`;
  token movement helpers include `transferFrom` (`0x23b872dd`).
* **No `approve(address,uint256)` selector (`0x095ea7b3`) in the bytecode.**
  The absence of an `approve` selector alone does not conclusively rule out
  every possible token authorization mechanism, but none has been established.
* Current USDC balance: 0. Ballet's USDC balance reads 1.324975 USDC
  (`1,324,975` base units); no allowance from a named lender to
  `EWBCreditBridge` has been verified.

So the Escrow cannot grant `EWBCreditBridge` an allowance with the mechanism
observed; until some token authorization path is verified on the Escrow, it
cannot serve as `fundingAddress`. Its release records are payment records, not
security, and it reads no deed.

## What certification still requires

1. Green Foundry CI on the final reviewed commit (`forge`, `foundry-unit`,
   `deed-hashes` passed on `be55cab`).
2. Exact deed-to-lock binding in the bridge gate (`enforcedFor(lockId, now)` —
   lock must be the authority's bound lock holding exactly rights 761 and 871).
3. Fail-closed USDC debt check at release (no unreadable recorder fallback).
4. Verified funding authorization: a named lender address holding USDC and an
   authorized allowance to `EWBCreditBridge` (or a verified authorization
   mechanism if the Escrow is to be used). Live read at block 26,744,254:
   Escrow 0 USDC, Ballet 1.324975 USDC; no allowance verified. The bridge is
   undeployed, so an on-chain allowance to its address cannot yet exist; the
   lender must be named and its commitment recorded first, then the allowance
   granted once the bridge address is fixed.
5. Authenticated Mainnet fork verification (repository variables and archive
   RPC secret; see `EWB-Fork-Preflight-Configuration.md`). Do not populate
   `APPROVED_ACTIVATION_IMPLEMENTATION` with a predicted, codeless address:
   the certified runtime SHA-256 check must pass on a deployed implementation.
6. Verified Escrow settlement compatibility, if the Escrow is used for any
   settlement leg.

Financial HOLD remains active; nothing is signed or broadcast.
