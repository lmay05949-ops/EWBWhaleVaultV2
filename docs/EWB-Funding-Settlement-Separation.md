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

Live read of the Escrow (`0x056C4FC994aA6e60212D440bEf5c4C5AEf25630D`, read at
Mainnet):

* 7,347 bytes of deployed code; unverified on Sourcify.
* Constructor arguments: `owner = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
  (Ballet), `paymentToken = USDC 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`.
* Selectors present include `milestoneCount()`, `getMilestone(uint256)`,
  `paymentToken()`, `getBalance()`, `ownerConfirm()`, `owner()`,
  `updateDeveloper(address)`, `totalFunded()`, `totalReleased()`,
  `milestones(uint256)`, `refundOwner()`, `contractActive()`, `getStatus()`;
  token movement helpers include `transferFrom` (`0x23b872dd`).
* **No `approve(address,uint256)` selector (`0x095ea7b3`) in the bytecode.**
  The absence of an `approve` selector alone does not conclusively rule out
  every possible token authorization mechanism, but none has been established.
* Current USDC balance: 0.

So the Escrow cannot grant `EWBCreditBridge` an allowance with the mechanism
observed; until some token authorization path is verified on the Escrow, it
cannot serve as `fundingAddress`. Its release records are payment records, not
security, and it reads no deed.

## What certification still requires

1. Green Foundry tests on the commit under review.
2. Exact deed-to-lock binding in the bridge gate (`enforcedFor(lockId, now)` —
   lock must be the authority's bound lock holding exactly rights 761 and 871).
3. Fail-closed USDC debt check at release (no unreadable recorder fallback).
4. Verified funding authorization: a named lender address holding USDC and an
   authorized allowance to `EWBCreditBridge` (or a verified authorization
   mechanism if the Escrow is to be used).
5. Verified Escrow settlement compatibility, if the Escrow is used for any
   settlement leg.

Financial HOLD remains active; nothing is signed or broadcast.
