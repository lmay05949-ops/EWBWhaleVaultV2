# EWB whole-system pledge — key-ready specification

Owner, lender, pledgee and sole collector: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
(Ballet wallet). Read-only specification; nothing is deployed, signed or
broadcast. This replaces per-token locks as the target instrument.

## 1. The instrument

One pledge over the **whole EWB ecosystem** as a single package — not one lock
per token:

- all EWB minting-right NFTs and the rights they represent, including
  636/640, 9332/9246/8949 and the unminted allocation;
- all current and future lock records, deeds, title documents, security
  interests and proceeds;
- **Hard Scan's appraisal and full deed rights**: Hard Scan's appraisal of the
  artworks/rights and full rights under the deeds, as stated by the owner,
  are part of the pledged package; no chain read proves an appraisal amount or
  a deed, so they sit in the signed off-chain annex with a document hash;
- the UK trademark **UK00003897277**, "Gorilla in a Pink Mask", filed
  5 April 2023, registered 30 June 2023 (owner-supplied record);
- all revenue and royalty streams, including the router streams
  (LP fees, stETH yield, dYdX funding, private-pool interest, minting-vault
  interest) and any royalty or licence receivable;
- all voting rights attaching to the tokens, collection, allocation and IP;
- all contracts, accounts, balances and claims of the ecosystem.

The pledgee/lender/collector is the owner wallet only. Borrowers may be any
approved borrower; the owner may originate, price, collect and close at its
discretion, from whoever, whenever. **Everything sits under one aggregate loan
total and one private credit line** — no per-borrower or per-token lock is the
instrument. All payments go to the owner wallet. There is no wealth-management
wrapper and no Ltd/SPV company: the on-chain `SPV_TREASURY` is the owner wallet;
the SPV exists only as that address on chain. **No high-street lender or bank
is used:** the credit line is backed by the on-chain stack and the owner's
private capital/private credit; no bank facility is assumed.

## 2. Hard terms ("Coutts standard" / no fluff)

- **No more fixing individual smart contracts:** stop patching the old minting
  vault, second minting vault, delta vault, gateway or clone one at a time.
  They remain legacy records inside the ecosystem schedule; the instrument is
  the one whole-system pledge below.
- **Single system ring-fence:** all ecosystem assets sit in one ring-fenced
  pledge; no individual-token locks, no fragmentation, no commingling with
  unrelated assets.
- **Coutts-standard lock-up:** 730-day term, hard lock, debt-gated release
  only after full repayment; no early withdrawal, no admin bypass, no
  re-pricing exercise. "Coutts standard" is the standard's name; the only
  `1.0.0-coutts` on chain is the delta-vault source version string, not a
  Coutts Bank relationship.
- **No pricing exercise:** ownership and the asset schedule are taken as
  established by the owner's instruction; no fresh valuation is commissioned
  for the pledge. (The on-chain ownership of 636/640 and 9332/9246/8949 is the
  owner wallet; the 60,889 ETH tier face and 14,037.46 ETH LTV credit are
  labelled projections, not a price.)
- **No individual token lock:** the pledge is recorded once against the whole
  system. Individual token locks are legacy and not part of this instrument.
- **Levy/loop:** the leverage loop is: lock whole ecosystem → ring-fence →
  draw USDC from a named lender → collect repayments/income to the owner
  wallet → restore capacity → repeat. Each loop is ring-fenced; no second
  pledge on the same ecosystem.
- **Strictly on-chain money:** only USDC/native assets actually held in
  addresses controlled by the owner or the facility can move. A pledge does
  not create cash, income or collateral on Aave; a chain read or a named
  funder is required before any draw.

## 3. Status against the live chain (block 26,698,754, 2026-12-24)

| Item | Live state |
| --- | --- |
| Whole-system pledge contract | **Not written/deployed as code beyond this spec**; no address |
| Existing lock | clone `0x7B9f…9A08` lock 2, tokens 636/640, 630 ETH face, active, no expiry (legacy per-token lock) |
| 9332/9246/8949 | unlocked, unassigned, owner wallet holds all three |
| Owner/SPV treasury | `0xc82A…46cf`: 1.324975 USDC; 0 WETH; 0.0372 ETH |
| Aave collateral | 0 on every EWB/owner account; Aave USDC liquidity 363,267,861.41 |
| Income streams | router sources: total income 0; income history 0; no stream has paid |
| Royalty | 0.00 ETH received by any EWB address 2022–2026; no grant on record |
| Trademark | UK00003897277, off-chain right; no on-chain pledge recorded |
| External lender/Circle | none named; no Circle Mint account id; no funding configured |
| Legal annex | none signed; deeds, trademark, royalty and voting pledges remain off-chain |

## 4. On-chain record needed (one contract, not a rebuild)

A single master pledge/lender registry, owner-wallet controlled, with no
per-token array and no individual lock function:

- immutable `pledgee = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`;
- one system pledge record: `pledgeDocumentHash`, `assetScheduleHash`,
  `pledgeTimestamp`, `active`;
- one borrower/loan book: `loanId → borrower`, `principal`, `collected`,
  `openedAt`, `closed`; **all loans roll into one aggregate loan total**
  (`totalPrincipal`, `totalCollected`, `totalOutstanding`), one private credit
  line; owner-only open/collect/close; no pooled depositors, no token list, no
  per-token lock;
- USDC only moved to the owner wallet; no other recipient;
- same audit/hardening standard as `EWBAaveDebtLinkedLock`: verified source,
  no external approval bypass, release only when debt is zero, events for
  every movement.

No contract is deployed by this document. No new duplicate lending system is
authorised. "Key ready" means the owner wallet is the only signer and
administrator; no other key has authority.

## 5. Key-ready checklist

- Signer / owner / pledgee / collector / SPV: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
- Authority: single owner key; no guardian/multisig/lawyer/bank key has been
  appointed; none is assumed.
- Deploy transaction: not prepared, not signed, not broadcast; source not
  finalised beyond this specification.
- Legal annex to sign/hash: deed assignment, trademark UK00003897277 pledge,
  royalty grant, total voting-right pledge, asset schedule and system pledge.
- Funding prerequisite: **private credit line backed by the on-chain stack, no
  high-street lender**; name the private funder and move USDC into a controlled
  address; currently only 1.324975 USDC is in the owner wallet. "Ready" means
  the specification/key layout is ready, not that the line is funded.
- First proof: 1,000,000 USDC drawdown on a Mainnet fork after collateral and
  funding are real; nothing in the current live state makes that draw succeed.
- Rule: no draw, release, signature or broadcast until the owner's explicit go.


## 6. Leverage line

- Stated tier face 60,889 ETH × tier LTVs = 14,037.46 ETH theoretical credit,
  capped by the 6,391 ETH vault ceiling. Live 630 ETH clone lock at 30% = 189
  ETH nominal; 0.03 ETH actual bridge reserve; 0 WETH/Aave collateral on all
  EWB accounts.
- A 1,000,000 USDC draw needs ~797 WETH of Aave collateral at 8,100 bps LTV
  (≈1,153 WETH at the 1.5 health floor; ≈1,549 USD/ETH reference). Projection
  only, not a balance.
- One aggregate loan total; one private credit line; ring-fenced leverage loop:
  draw → collect to owner wallet → reduce debt → restore capacity → repeat.
