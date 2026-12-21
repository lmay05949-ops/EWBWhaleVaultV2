# Revolut (native ETH) route — what needs changing

Check of the Revolut-route report against the sources, 2026-12-21. Read-only:
nothing is signed, deployed, funded, locked or transferred.

## 1. What the report gets right

- **The existing bridge settles in USDC only.** `EWBCreditBridge` moves USDC
  through `IERC20.transferFrom(fundingAddress, borrower, principalUsdc)` and
  records `principalUsdc`, `outstandingUsdc`, `repaidUsdc`,
  `writtenOffUsdc`, `claimUsdc` in USDC base units (6 decimals,
  `usdcDecimals`); its cap `maxPerLockUsdc`, its LTV credit figure and its
  `deployedForLock` conversion are all USDC-denominated. It has no ETH
  accounting at all.
- **Native ETH collateral and the lien are in place.** `EWBWhaleVaultLifecycle`
  reads `account.balance`; `EWBTokenBoundAccount` holds `lienETH` on
  `address(this).balance`; the claim pays only `OWNER` and is capped at the
  recorded lien and at the outstanding claim at the oracle price.
- **The USDC escrow reserve is enforceable.** `UsdcEscrowLeg.release` cannot
  drop below `reserveUsdc()` once `setBackingToken(AtomicErc6551Token)` is
  set (the reserve is the Atomic token's whole supply at 1 unit = 1 USDC).
- **Nothing is deployed, locked or transferred.** No contract creation exists
  at `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, so there is **no funding
  transaction hash** to send: no ETH has been deposited or lent, and the
  wallet's history shows none.
- **No native ETH lending bridge exists yet** in the repository.

Test count correction: the latest Cloud Build preview reports **77 passed, 0
failed** (not 75) — lifecycle 19, fresh-lock fork 6, selective-layer 3,
three-right 49 — at the fork block of that run; the tests are not an audit.

## 2. What a native ETH lending bridge has to be

A separate contract, not a change of currency string in `EWBCreditBridge`:

| Need | Requirement |
| --- | --- |
| Contract | `EWBEthCreditBridge` — its own address, immutable, non-proxy, no delegatecall/selfdestruct |
| Funded liquidity | ETH held by the bridge itself (liquidity in wei); a funder sends ETH to it; owner-only `withdrawLiquidity` may take only the ETH above the total outstanding debt (`AboveOutstandingLiquidity` otherwise), to `OWNER` only |
| ETH-denominated debt | `principalWei`, `outstandingWei`, `repaidWei`, `writtenOffWei`, `dueAt`; one open loan per lock (`LockAlreadyFinanced`); no USDC units anywhere |
| Lend terms | reads the vault lock (`getLock`: active, bound, unexpired, face), the oracle's per-tier floor and ETH/USD (±5 % deviation, stale read reverts), LTV in bps of the ETH face, a per-lock cap in wei, liquidity ≥ principal; `dueAt = min(now + term, expiresAt)` like the USDC bridge |
| Settlement | the principal ETH is sent to the configured **Revolut ETH deposit address** (`recipient`, owner-set; no address is invented here — it must be supplied from the Revolut app); repayment is ETH (`repay` payable / `repayFor` with the payer's ETH) and reduces `outstandingWei` |
| Default | owner records default after `dueAt` with a claim outstanding; write-off is recorded apart from repayment; no price-only trigger (Option A, default-only enforcement) |
| Collateral segregated | the bridge never touches the 22 / 315 / 315 ETH in the ERC-6551 accounts; the loan ETH is the bridge's own liquidity; the vault lien stays on the accounts and is claimed separately (`claimAccountLien`) |
| Recipient / surplus | the delegated recipient (Revolut) receives only the lent principal; the borrower's surplus in the account stays in the account |

## 3. What must change in the existing contracts for it

1. **One wired bridge slot in the vault.** `EWBWhaleVaultLifecycle` has a
   single one-time `creditBridge` (its `outstandingDebt(lockId)` blocks
   unlock; `onlyBridge` receives `reportFinancing` / `recordDefault` /
   `reportRepayment`). An ETH bridge either takes that slot (then the USDC
   bridge is not wired) or the vault needs a second, separate bridge pointer
   for the ETH route.
2. **The vault's numbers are USDC-shaped.** `reportFinancing` stores
   `principalUsdc` / `claimUsdc` in USDC base units and `claimAccountLien`
   converts the claim to ETH with `claimUsdc * 1e12` (6-decimal USDC). If the
   ETH bridge reports wei into those fields, that conversion and the
   `AboveObligation` cap would misread them; the vault needs an ETH-denominated
   claim path (or a distinct ETH credit bridge slot with its own accounting).
3. **A new contract and its tests.** `EWBEthCreditBridge.sol` as in section 2,
   plus unit tests (double financing refused, ETH repayment and part
   repayment, default, write-off apart from repayment, liquidity withdrawal
   above outstanding debt only, per-lock cap and LTV, lock expiry cap) and a
   fork test against the real collection, registry, vault and oracle.
4. **The Revolut address is an input, not a constant.** It must be passed to
   the bridge (constructor or `setRecipient(address)`); no address is written
   into the source until supplied by the owner.

## 4. What this does not change

- The 652 ETH collateral allocation (22 / 315 / 315 native ETH in the three
  ERC-6551 accounts) stays segregated and is not spendable loan proceeds.
- The ERC-6551 lien protection, `reserveUsdc()` escrow protection, the
  730-day term with capped maturity, the three slices of the Atomic route
  and the USDC-only Circle leg stay as they are.
- Aave stays out; the Atomic route remains USDC-backed; the layer token is
  non-redeemable.

## 5. What is still missing before any Revolut facility

- The Revolut ETH deposit address (owner-supplied) and the ETH liquidity
  funding (a transfer to the bridge) — neither exists; no funding transaction
  hash exists.
- The new contract, its tests and its deploy steps.
- Independent valuation evidence for the 22 and 315 ETH floors.
