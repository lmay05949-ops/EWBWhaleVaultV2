# Can the existing Escrow be the financing agreement?

Short answer: the Escrow can be the **settlement leg** (two-party approvals,
conditional USDC release), but it is not the **financing commitment** and it is
**not the `fundingAddress`** as currently designed. Funding and settlement are
kept separate; the Escrow is left untouched. See
`EWB-Funding-Settlement-Separation.md` for the current split.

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
2. **The deed → lender link is source-only.** At source the bridge now reads
   `EWBMintingRightsAuthority`: `setDeedAuthority` wires it once, and `finance`
   requires `enforced(now)` plus `enforcedFor(lockId, now)`, so the enforced
   deed must be bound to the exact lock (rights 761/871). The authority records
   the deed and holds no funds; it cannot move USDC. Neither contract is
   deployed, so "the deed is recognised by a funded lending position" is not
   true on chain yet (audit at block 26,744,031: 0 collateral, 0 debt,
   0 delegation, bridge and authority undeployed).
3. **The Escrow's own records are payment records, not security.** A
   conditional USDC release does not create a lien over unminted rights 761/871
   and cannot stop an unlock; the authority's `locked` state and the bridge's
   `beforeUnlock` do that, and neither is wired to an escrow.

## Superseded: using the Escrow as the funding address

The earlier suggestion to use the Escrow as `fundingAddress` is superseded:
live reads of `0x056C4FC994aA6e60212D440bEf5c4C5AEf25630D` show no
`approve(address,uint256)` selector (`0x095ea7b3`) in its bytecode and a zero
USDC balance. That alone does not conclusively rule out every possible token
authorization mechanism, but none has been established; the Escrow cannot be
used as `fundingAddress` unchanged. A separate funded lender must hold the USDC
and authorize the bridge.

The bridge gate now exists at source: `finance` requires the deed authority's
`enforcedFor(lockId, now)` on the bridge's own vault, so the deed must be
enforced for the exact lock (rights 761/871). The authority's `release()`
requires expiry, zero WETH debt, and a readable `outstandingByLock(lockId)`
(reading zero) from its configured recorder, failing closed otherwise.

## Status

Live reads at block 26,744,254 (Mainnet): the Escrow `0x056C…630D` holds 0
USDC; its `owner()` is the deployer EOA `0x3f32…4912` and its `developer()` is
Ballet `0xc82A…46cf`; it has no `approve` selector; it has 0 milestones,
`contractActive()` false, 0 funded/released. No lender allowance to
`EWBCreditBridge` has been verified. The bridge and authority are undeployed;
every involved Aave account reads 0 collateral / 0 debt / 0 delegation.
Financial HOLD remains active; nothing is signed or broadcast.
