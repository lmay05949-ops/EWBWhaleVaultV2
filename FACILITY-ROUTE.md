# Facility route — private credit against the art / IP stack

Read-only note. Nothing here is an offer, a valuation or a claim of funding;
the only read values are the ones already recorded in `SIGNING-PACKAGE.md` and
`FULL-AUDIT.md`.

## What the stack supports, and what it does not

- **The layer token stays pure accounting.** `ForkUsdcGorilla` carries no
  lender logic, no redemption, no LTV, no APR, no bridge read: it is the
  wallet's layer row ("Atomic Backed USDC") whose transfers require the
  confirmed lock, the USDC escrow covering the supply and the atomic token's
  own backing read.
- **Facility terms live outside it.** LTV, APR, covenants, tenor,
  enforcement and settlement rules belong to the credit agreement — not to any
  contract pushed here. `EWBCreditBridge` is the only place with an
  `ltvBps` (owner-set) and it is outside the layer token's gate.
- **The borrower should not be the cold wallet.** A private-credit lender
  normally wants a corporate or SPV borrower, a valuation memo and an
  enforceable security package — not a personal signing key. The wallet
  `0xc82A…46cf` stays the beneficiary/signer for the chain calls; the legal
  borrower sits beside it.
- **What a public pool would not price:** UK trade mark `UK00003897277`, the
  ERC-6551 locks and the bespoke lock structure are not liquid collateral;
  bespoke underwriting is the expected route, and any rate quoted is that
  route's, not this code's.

## Ring-fence that stays intact

- Outside the layer and its transfer gate: L1T / L2T / L3T, AAVE, CRO, PERP,
  `EWBCreditBridge`, and the Aave-side terms (E-Mode 0, the 855162000
  section-6c cap to `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`).
- Hold on Mainnet deploys, broadcasts and nonce 685 signing until four things
  are in hand: a live RPC read of the nonce and ETH balance, receipt-backed
  deployment targets, `cast sig` selectors with decoded calldata, and an
  explicit gas limit with a tip buffer (never 18 wei).
- The off-chain Circle Mint `personal_sign` address-proof message (§C) remains
  the only non-transaction exception, and still needs its Circle account id.
