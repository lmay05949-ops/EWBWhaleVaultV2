# Circle lock-up agreement — draft term sheet

**Draft for discussion only. Not legal advice and not an offer. Nothing here is
agreed with Circle, and nothing is signed, deployed or broadcast.**

## 1. Parties

| Party | Detail |
| --- | --- |
| Account holder | Wayne Lee Fyffe (sole proprietor; confirm the exact KYB string) |
| Wallet / settlement address | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| IP reference | `UK00003897277` (stated by the holder) |
| Counterparty | Circle Mint — to be onboarded and agreed in writing; no terms below are Circle's until Circle signs them |

## 2. What is locked up

- **Leg A — the rights.** Two fresh EWB rights, each at **315 ETH face** (630
  ETH combined), each locked by the vault's own `lockMintingRights` record inside
  its own ERC-6551 account (account holding that right's own WETH; 636 and 640
  excluded; tiers assigned before locking; the fresh token IDs read from the
  mint logs). The 315 ETH is a **recorded valuation, not ETH or WETH held**.
- **Leg B — the USDC.** USDC `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`
  held in the escrow contract (`UsdcEscrowLeg`), read live before any release
  (`balanceOf(escrow) * 1e12 >= totalSupply`).
- **The circle credit.** A credit line with Circle Mint in **USDC only** — no
  WETH debt — issued on the USDC escrow, not on a wallet balance or an
  off-chain promise. No Circle funding is claimed until a USDC transfer from
  Circle is read on-chain at a block.

## 3. Lock-up terms

| Term | Value | Source |
| --- | --- | --- |
| Lock term | **365 days** (vault `LOCK_TERM`) | vault constant |
| Extension ceiling | 730 days | lifecycle source — owner acceptance still open |
| Face per lock | 315 ETH (valuation) | vault tier table |
| LTV | 8,100 bps (81 %) | deploy-workflow default, owner-set on the bridge, not a constant |
| Floor deviation band | 500 bps (±5 % of the face) | vault rule |
| Per-lock USDC cap | 200,000 USDC | deploy-workflow expectation |
| Collateral | the two locked rights only | 630 ETH combined face |

## 4. While the debt stands

- No release of the lock, no withdrawal of the collateral, no unlocking of the
  minting rights while any USDC is outstanding on that lock (the bridge's
  `outstandingDebt(lockId) != 0` blocks the gate; `beforeUnlock` and
  `beforeWithdraw` revert `DebtOutstanding`).
- Tiering is set before the lock; a frozen tier table refuses `setTokenTiers`.
- Two known gaps to fix before collateral is committed: a lock without borrowing
  cannot follow the existing unlock path even after 365 days, and the owner can
  release the WETH lien without waiting for expiry.

## 5. Release

- On repayment in full: both legs released together — the lock released, the
  escrow USDC reconciled to zero outstanding, and the rights withdrawn to the
  holder.
- On default: seizure under the vault's liquidation path (a lock past its term, or
  one the bridge records debt on), with recovery capped at the liquidated
  right's outstanding debt and its own escrow.

## 6. What is not set (owner to decide)

- The **APR / rate**, the tenor schedule beyond 365 days, and any fees — a
  Circle Mint / credit-agreement term, not a value in this repository.
- The **funding address** (an optional open item; it blocks financing, not the
  four deploys).
- The **guardian** and the **730-day extension ceiling**.
- **Valuation evidence** for the 315 ETH and 22 ETH floors — the oracle cap is
  a technical limit, not a valuation.
- No independent audit exists for the deployment commit; tests are not an audit.

## 7. Boundaries

- Aave stays out: E-Mode 0, the 855162000 (855.162 USDC) section-6c cap to
  `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`, and `EWBCreditBridge` debt
  are excluded from the lock-up.
- L1T / L2T / L3T, AAVE, CRO and PERP are outside the lock-up.
- The layer token is **non-redeemable**: real USDC is the only redeemable
  asset, and Circle issuance remains off-chain.
