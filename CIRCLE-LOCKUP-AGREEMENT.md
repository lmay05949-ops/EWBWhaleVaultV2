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
  not be quoted as, or conflated with, the **652 ETH** face or the **652 native
  ETH** backing target.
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
- **Leg B — the USDC, reserve-protected.** USDC
  `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` held in the escrow contract
  (`UsdcEscrowLeg`), read live before any release (`balanceOf(escrow) * 1e12 >=
  totalSupply`). The escrow is linked once to the Atomic token by the owner
  (`setBackingToken`, one-time); before that link a release reverts
  `BackingTokenNotSet`. From the link, `release` reverts `ReserveProtected`
  if the remaining USDC would fall below the Atomic token's reserve — the
  token's whole supply at 1 unit = 1 USDC, rounded up — so the backing USDC
  cannot be withdrawn while the tokens it backs are outstanding; only the
  surplus above the reserve can leave, and only to `0xc82A…46cf`.
- **The circle credit.** A credit line with Circle Mint in **USDC only** — no
  token debt — issued on the USDC escrow, not on a wallet balance or an
  off-chain promise. No Circle funding is claimed until a USDC transfer from
  Circle is read on-chain at a block.

## 3. Lock-up terms

| Term | Value | Source |
| --- | --- | --- |
| Initial lock term | **730 days** (vault `LOCK_TERM`) | vault constant |
| Extension ceiling | 1,095 days total (365 days of extension room) | lifecycle source — owner acceptance still open |
| Face per right | **22 ETH / 315 ETH / 315 ETH** (three fresh rights) | vault tier table |
| Total face | **652 ETH** (recorded valuation) | vault records |
| Backing target | **652 native ETH** — 22 / 315 / 315, one ERC-6551 account per right, never pooled | read per account |
| Not this agreement's face | 630 ETH — the V2 clone's two-lock record (2 × 315 ETH on 636/640) | clone record |
| LTV | 8,100 bps (81 %) | deploy-workflow default, owner-set on the bridge, not a constant |
| Floor deviation band | 500 bps (±5 % of the face) | vault rule |
| Requested facility | **1,000,000 USDC** | owner request — subject to the allocation and to Circle's acceptance |
| Per-lock USDC cap | at least **483,128.84 USDC** (the 200,000 default is insufficient) | owner-set on the bridge (`setMaxPerLockUsdc`) |
| Excluded token IDs | **636 and 640** | vault constants |
| Collateral | the three locked rights only | 652 ETH combined face |

### 3.1 The $1,000,000 allocation

At the 81 % LTV and the minimum theoretical reference price of about
$1,893.51 per ETH, a proportional allocation is:

| Token | ETH face | USDC allocation |
| --- | --- | --- |
| 9332 | 315 | $483,128.83 |
| 9246 | 315 | $483,128.83 |
| 8949 | 22 | $33,742.34 |
| Total | 652 | $1,000,000.00 |

A uniform per-lock ceiling of at least **483,128.84 USDC** covers a
proportional split, subject to each lock's own valuation check at the oracle
price at finance time. The 200,000 USDC ceiling is insufficient. These
figures assume actual eligible collateral and available funding.

## 4. While the debt stands — Option A: default-only enforcement

- **Default-only enforcement.** Collateral remains restricted throughout the
  agreed term. Enforcement may occur only after a recorded financing default:
  the bridge's `markDefault` after the maturity, when a claim remains
  outstanding. The vault accepts a default only from the wired bridge — the
  guardian cannot record one on its own. Market price movements alone are not
  a default, and no enforcement is taken for mere expiry before maturity.
- **Recovery limits.** A recovery is limited to the enforceable outstanding
  obligation and agreed recovery costs: the vault's claim is refused above the
  outstanding claim valued at its oracle ETH/USD price (a stale read reverts)
  and above the recorded lien; a claim is paid only to the agreed owner wallet
  `0xc82A…46cf`. Any surplus remains in the account for the borrower / holder
  and is never swept by the claim.
- **Atomic USDC reserves stay segregated — enforced in the escrow source.**
  The USDC in the escrow is the Atomic token's 1:1 reserve and is not
  available for unrelated debt recovery: `UsdcEscrowLeg.release` is owner-only,
  pays only `0xc82A…46cf`, and reverts `ReserveProtected` if the remaining
  USDC would fall below the Atomic token's reserve (`reserveUsdc()` reads the
  token's `totalSupply()`); only the surplus above the reserve can be
  released. Only the deed's lien is enforced for the credit. A write-off is
  recorded as written-off USDC, apart from repaid USDC: recorded zero
  outstanding debt does not itself establish that Circle received payment.
- **365/730-day release without borrowing — fixed in the lifecycle source.**
  `unlockMintingRights` accepts a `Bound` right that was never financed once
  the term has run: no loan is required, no debt may stand on the bridge, the
  account must still hold its own ETH and its lien must be released. The
  vault may release the lien only in `Bound`, `Repaid` or `Resolved`, never in
  `Financed` or `Defaulted`.
- **Term matching — fixed in the bridge source.** The initial lock term is
  730 days and the bridge term is 730 days; the bridge caps the maturity at
  the lock's expiry (`dueAt = min(now + term, expiresAt)`), so a financing
  after binding never outlives the collateral.
- Tiering is set before the lock; a frozen tier table refuses `setTokenTiers`.
- No release of the lock, no withdrawal of the collateral and no unlocking of
  the minting rights while any USDC is outstanding on that lock (the bridge's
  `outstandingDebt(lockId) != 0` blocks the gate; `beforeUnlock` and
  `beforeWithdraw` revert `DebtOutstanding`).

## 5. Release

- On repayment in full: the rights and the escrow leg released together — each
  lock released, the escrow USDC reconciled to zero outstanding, and the rights
  withdrawn to the holder.
- On default: enforcement under section 4 only — the deed's lien claimed to the
  owner wallet, the recovery recorded, the remainder written off and the lock
  resolved, with the surplus ETH left in the account.

## 6. What is not set (owner / Circle to finalise)

- The **APR / rate**, the tenor schedule beyond the 730-day term, and any fees —
  a Circle Mint / credit-agreement term, not a value in this repository;
  nothing is set until it is agreed in writing.
- The **funding address** (an optional open item; it blocks financing, not the
  four deploys).
- The **guardian** and the **1,095-day extension ceiling**.
- **Valuation evidence** for the 22 ETH and 315 ETH floors — the oracle cap is
  a technical limit, not a valuation.
- **Circle's acceptance** — no terms here are Circle's until Circle signs.
- No independent audit exists for the deployment commit; tests are not an audit.

## 7. Boundaries

- `EWBCreditBridge` debt is excluded from the lock-up.
- L1T / L2T / L3T, CRO and PERP are outside the lock-up.
- The layer token is **non-redeemable**: real USDC is the only redeemable
  asset, and Circle issuance remains off-chain.
