# Can the existing Escrow be the financing agreement?

Short answer: the Escrow can be the **settlement leg** (two-party approvals,
conditional USDC release), but it cannot by itself be the **financing
commitment**. Keeping it is fine; the enforceable commitment has to be created
on the deed/bridge side and wired to the Escrow's address.

## What the Escrow already covers (as described)

| Capability | Covered by Escrow? | What it still needs |
| --- | --- | --- |
| Two-party agreement | yes | — |
| Digital approvals | yes | — |
| USDC settlement | yes | funds and an approved spender |
| Conditional payment releases | yes | a condition the chain can read |
| Trademark security enforcement | no | deed/authority record |
| NFT minting-rights enforcement | no | a lock record (no lock over 761/871 exists yet) |
| Debt issuance | no | the credit bridge's loan record |
| Aave borrowing | no | a funded Aave position (all accounts read 0) |

## Why the Escrow alone is not the commitment

1. **An escrow releases money on conditions; it does not owe money.** A
   financing commitment is the lender's obligation to fund against the deed,
   the LTV and the term, and the borrower's obligation to repay. Today the only
   contract that records that is `EWBCreditBridge` (principal, outstanding,
   due date, default, write-off) — and it is not deployed.
2. **No contract enforces the deed → lender link.** The bridge checks
   `vault.getLock` and the tiered oracle, and never reads
   `EWBMintingRightsAuthority` or a `deedId`. The authority records the deed
   (`approveDeedByController`, `bindLock`, `enforced`) but holds no funds and
   cannot move USDC. So "the deed is recognised by a funded lending position"
   is not true on chain yet (audit at block 26,744,031: 0 collateral, 0 debt,
   0 delegation, bridge and authority undeployed).
3. **The Escrow's own records are payment records, not security.** A
   conditional USDC release does not create a lien over unminted rights 761/871
   and cannot stop an unlock; the authority's `locked` state and the bridge's
   `beforeUnlock` do that, and neither is wired to an escrow.

## Minimal way to keep the Escrow and still have an enforceable commitment

Treat the Escrow as the **fundingAddress**, not as the agreement:

* the Escrow holds the USDC and approves `EWBCreditBridge` for the exact draw;
  the bridge's `finance(lockId, borrower, principal)` pays the borrower from
  `fundingAddress` and records the obligation (existing code);
* add one gate to the bridge: `finance` requires
  `EWBMintingRightsAuthority.enforced(block.timestamp)` and the bound deed
  (`deedHash`) for the lock's rights — the missing enforceable link;
* keep release conditional: the bridge already refuses `beforeUnlock` while
  USDC is outstanding; the Escrow's release condition reads that, not a
  separate deed settlement contract;
* the authority's `release()` already requires expiry **and** zero WETH debt,
  so the 730-day and repayment conditions stay where they were audited.

Tradeoff: the bridge needs one new immutable (the authority address) and one
extra external call per `finance`, and a fresh deployment/certification; the
Escrow contract itself is not modified. Without that gate the Escrow can settle
payments but nothing on chain ties a payment to the deed.

## Status

No fresh on-chain verification of the Escrow was possible here: no Escrow
address appears in these repositories. The last live reads (block 26,744,031)
still show every involved Aave account at 0 collateral / 0 debt / 0 delegation,
`EWBCreditBridge` and `EWBMintingRightsAuthority` undeployed, and no lock over
761/871. Financial HOLD remains active.
