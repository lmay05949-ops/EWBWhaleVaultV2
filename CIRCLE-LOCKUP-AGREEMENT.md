# Circle lock-up agreement — draft term sheet

**Draft for discussion only. Not legal advice and not an offer. Nothing here is
agreed with Circle, and nothing is signed, deployed or broadcast. Signing and
go-live follow successful verification; they never precede it.**

## 1. Parties

| Party | Detail |
| --- | --- |
| Account holder | Wayne Lee Fyffe (sole proprietor; confirm the exact KYB string) |
| Wallet / settlement address | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| IP reference | `UK00003897277` (stated by the holder) |
| Counterparty | Circle Mint — to be onboarded and agreed in writing; no terms below are Circle's until Circle signs them |

## 2. What is locked up

- **Minting authority — one V1 vault, exactly three fresh rights.** One vault
  only, `EWBWhaleVaultLifecycle`, and exactly three fresh EWB rights: **22 ETH**,
  **315 ETH** and **315 ETH** face (652 ETH combined face valuation). Each right
  has its own reservation and binding record in that one vault and its own
  ERC-6551 account, bound to its own freshly minted token ID (read from the
  collection's `Mint` events, never guessed). No fourth right, no second vault
  and no replacement token sits inside this agreement.
- **The 630 ETH is a different record.** 630 ETH is the earlier two-lock face on
  the V2 clone `0x7B9f…9A08` (2 × 315 ETH, both locks recorded on 636 and 640).
  It is a separate recorded face: it is not this agreement's face, and it must
  not be quoted as, or conflated with, the **652 ETH** face or the **652 ETH**
  backing target.
- **Face is a valuation, not held assets.** The 22 / 315 / 315 ETH (652 ETH
  combined) is a **recorded valuation — not ETH held, not paid-up ETH, not
  USDC, and not cash collateral**.
- **Backing — 652 ETH, native, individually segregated.** The backing target is
  **652 native ETH**, held as **22 ETH, 315 ETH and 315 ETH in the three
  separate ERC-6551 accounts** — each account holds its own right's native ETH,
  never pooled, never one account backing another right, and never the wallet's.
  The vault reads each account's own ETH balance at binding, and the account's
  lien keeps that ETH in place while a debt stands. It is verified only when
  each account's balance is read on chain; until then it is a target, not
  verified backing.
- **Existing rights excluded.** Token IDs **636 and 640** are excluded from this
  agreement and refused by the vault: they are the old pair's tokens, not any of
  the three fresh rights.
- **Asset separation.** The account balances (held per right in native ETH,
  immediately spendable ETH), and USDC (in the escrow) are distinct assets:
  the account ETH is not USDC; the recorded face is neither; the USDC credit
  is not the account ETH. No token is wrapped, held or read on this route.
- **Leg B — the USDC.** USDC `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`
  held in the escrow contract (`UsdcEscrowLeg`), read live before any release
  (`balanceOf(escrow) * 1e12 >= totalSupply`).
- **The circle credit.** A credit line with Circle Mint in **USDC only** — no
  token debt — issued on the USDC escrow, not on a wallet balance or an
  off-chain promise. No Circle funding is claimed until a USDC transfer from
  Circle is read on-chain at a block.

## 3. Lock-up terms

| Term | Value | Source |
| --- | --- | --- |
| Lock term | **365 days** (vault `LOCK_TERM`) | vault constant |
| Extension ceiling | 730 days | lifecycle source — owner acceptance still open |
| Face per right | **22 ETH / 315 ETH / 315 ETH** (three fresh rights) | vault tier table |
| Total face | **652 ETH** (recorded valuation) | vault records |
| Backing target | **652 native ETH** — 22 / 315 / 315, one ERC-6551 account per right, never pooled | read per account |
| Not this agreement's face | 630 ETH — the V2 clone's two-lock record (2 × 315 ETH on 636/640) | clone record |
| LTV | 8,100 bps (81 %) | deploy-workflow default, owner-set on the bridge, not a constant |
| Floor deviation band | 500 bps (±5 % of the face) | vault rule |
| Per-lock USDC cap | 200,000 USDC | deploy-workflow expectation |
| Excluded token IDs | **636 and 640** | vault constants |
| Collateral | the three locked rights only | 652 ETH combined face |

## 4. While the debt stands

- No release of the lock, no withdrawal of the collateral and no unlocking of
  the minting rights while any USDC is outstanding on that lock (the bridge's
  `outstandingDebt(lockId) != 0` blocks the gate; `beforeUnlock` and
  `beforeWithdraw` revert `DebtOutstanding`).
- Tiering is set before the lock; a frozen tier table refuses `setTokenTiers`.
- **365-day expiry without borrowing — fixed in the lifecycle source.**
  `unlockMintingRights` accepts a `Bound` right that was never financed once
  365 days after binding have run: no loan is required, no debt may stand on the
  bridge, the account must still hold its own face and its lien must be
  released. A lock without borrowing can now follow the full unlock path.
- **The account lien cannot be released early — fixed in the lifecycle
  source.** `releaseAccountLien` is refused while a secured obligation remains
  (the lock is `Financed` or `Defaulted`); the vault may release the lien only
  while `Bound` (never borrowed), `Repaid` or `Resolved`. Unlock is refused
  while the lien is still set (`LienStillSet`).
- Unlock therefore requires all of: 365 days after binding, no bridge debt, no
  lien set, and — after Bound or Repaid — the account still holding its face.

## 5. Release

- On repayment in full: the rights and the escrow leg released together — each
  lock released, the escrow USDC reconciled to zero outstanding, and the rights
  withdrawn to the holder.
- On default: seizure under the vault's liquidation path (a lock past its term,
  or one the bridge records debt on), with recovery capped at the liquidated
  right's outstanding debt and its own escrow.

## 6. What is not set (owner / Circle to finalise)

- The **APR / rate**, the tenor schedule beyond 365 days, and any fees — a
  Circle Mint / credit-agreement term, not a value in this repository; nothing
  is set until it is agreed in writing.
- The **funding address** (an optional open item; it blocks financing, not the
  four deploys).
- The **guardian** and the **730-day extension ceiling**.
- **Valuation evidence** for the 22 ETH and 315 ETH floors — the oracle cap is
  a technical limit, not a valuation.
- **Circle's acceptance** — no terms here are Circle's until Circle signs.
- No independent audit exists for the deployment commit; tests are not an audit.

## 7. Boundaries

- `EWBCreditBridge` debt is excluded from the lock-up.
- L1T / L2T / L3T, CRO and PERP are outside the lock-up.
- The layer token is **non-redeemable**: real USDC is the only redeemable
  asset, and Circle issuance remains off-chain.
