# EWB V2 — Borrowing Availability and Important Limitation

Status: **HOLD**. The four fresh contracts are prepared and tested, not
deployed; no reservation, binding, account, WETH deposit, lien, loan, approval
or transfer has been made on chain. The controlling values are in
`DEV-PIN.md` — read it with this page and do not drift from it.

## Theoretical capacity is not withdrawable cash

The approved collateral allocation is 652 WETH of face across three separately
held rights:

| NFT | Tier | Face / WETH backing | Status |
| --- | --- | ---: | --- |
| #4283 | SUPER_RARE (1) | 22 WETH | approved, not reserved |
| #5919 | EPIC (0) | 315 WETH | approved, not reserved |
| #6037 | EPIC (0) | 315 WETH | approved, not reserved |
| #6234 | — | — | spare, unused |
| **Total** | | **652 WETH** | three rights, separately held |

These are the approved amounts, not current balances. Each right's WETH is to
be held at that right's own ERC-6551 account (the canonical registry account
of the recorded implementation `0xCe3f…f0FC`, not deployed yet); the three are
separate and must not be pooled or double-counted.

At the approved **81% LTV (8100 bps)**, the arithmetic ceiling is
**528.12 ETH-equivalent** (652 × 0.81): 4283 at 17.82, 5919 and 6037 at 255.15
each. This is a theoretical ceiling only. It is not money automatically
available to withdraw, a lender commitment, or a guarantee that any amount can
be borrowed.

The agreed lending route in this repository is the credit bridge
`EWBCreditBridge`, which lends **USDC** (not ETH), pulled from its
`fundingAddress` by `finance(lockId, borrower, principalUsdc)`. Its limits
apply before any amount is real:

- the LTV (81%) of the lock's face at the oracle ETH/USD price: at the last
  recorded price (1545.57 ETH/USD) that is ~394,352 USDC for a 315 ETH right
  and ~27,542 USDC for the 22 ETH right;
- the oracle floor within ±5% of the face-relative floor (deviation 500 bps)
  and fresh (manual floor max age, Chainlink max age);
- a **per-lock USDC cap** (`maxPerLockUsdc`): an owner decision, with no
  default in the deploy script — the 100,000 USDC used in the CI dry run is an
  input, not an approval. It binds before the LTV;
- the term: 365 days, the vault's `LOCK_TERM()`; the bridge term and the
  vault term must be equal.

## Conditions required for an actual loan

Actual borrowing requires all of the following:

1. A lender willing to provide the funds — here, a named funding address
   (`setFundingAddress`, owner-only, not yet named). The administrator wallet
   (holding ~1.325 USDC) is not assumed to be the liquidity provider.
2. Sufficient lending liquidity — the funding address must hold the USDC
   principal and must have approved the bridge (USDC `approve` sent from the
   funding address). `finance` reverts `InsufficientFacilityUsdc` when short.
3. A fully implemented, deployed and verified borrowing integration that
   supports the intended collateral and loan asset — deployed and verified
   `EWBWhaleVaultLifecycle` and `EWBCreditBridge` (not yet deployed), the
   `EWBTokenBoundAccount` implementation, and for each right an ERC-6551
   account with code, bound to its token, holding its own WETH for the face.
4. All required collateral deposits, approvals and borrowing permissions —
   reserve first (`reserveRight`), then `bindRight` on the actual minted token
   ID, with the account's own WETH ≥ face, the oracle tier floor (315 / 22 ETH)
   fresh, the account lien set (`setLien` by the holder), and the owner-only
   bridge configuration in place (vault, oracle, USDC, funding address, LTV
   8100, deviation 500, per-lock cap, term 365 days).
5. Successful on-chain transactions, followed by independent verification that
   the borrowed funds were received by the intended recipient.

**Deployment of the EWB V2 contracts, creation of ERC-6551 accounts or
depositing WETH does not, by itself, create a loan or guarantee access to
funds.**

### Timing limit and the atomic route

`bindRight` starts the 365-day clock (`expiresAt = boundAt + LOCK_TERM`) and
`reportFinancing` refuses a loan due after the collateral expires
(`LoanOutlivesCollateral`). The bridge sets `dueAt = block.timestamp +
termSeconds`. With the term required to equal the vault's 365 days, a plain
two-transaction route (`bindRight`, then `finance` in a later block) would have
`dueAt > expiresAt` and revert `LoanOutlivesCollateral`.

`bindAndFinance(lockId, tokenId, borrower, principalUsdc)` on the lifecycle
vault (owner-only, not paused) does both in one transaction: it binds the right
and calls the bridge's `finance`, which is callable by the owner or by the
configured vault only. The bind and the loan therefore succeed or revert
together, and the loan is reported at `boundAt`, so `dueAt == expiresAt`. The
bridge's checks (oracle floor within ±5%, LTV, per-lock cap, funding address)
and the 365-day term are unchanged.

No borrowing, withdrawal or lender commitment may be represented as completed
until independently verified on-chain with transaction hashes and read-back
evidence.

## Scope and safety

- The three approved EWB allocations remain separate; WETH must not be pooled
  or double-counted.
- NFT #636 and NFT #640 are excluded from the three-lock EWB lifecycle
  allocation (the vault refuses them on chain). Any separate use of #640 as
  collateral requires its own explicit review and approval. #6234 is spare and
  unused.
- While the account lien stands, the ERC-6551 account refuses to pay its WETH
  out (`LienProtected`); unlocking requires the debt resolved, the 365 days
  elapsed and the lien released.
- The Aave delegated-borrow route is a separate integration and must not be
  treated as operational merely because the core EWB V2 contracts are deployed;
  the credit bridge does not use Aave, and the Aave USDC debt token is not part
  of this bridge.
- WETH is not native ETH. Paying network gas in ETH requires a separately
  verified source of native ETH and any necessary unwrap transaction.
