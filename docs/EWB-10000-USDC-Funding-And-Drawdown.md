# 10,000 USDC funding commitment and drawdown steps

Read-only review at Ethereum Mainnet block **26,744,348**. Financial HOLD active.
The new `EWBCreditBridge` is undeployed. Nothing signed or broadcast.

## Requested funding parameters

| Parameter | Requirement |
| --- | --- |
| Initial drawdown | 10,000 USDC |
| Network | Ethereum Mainnet (chain 1) |
| Security | EWB rights #761/#871 |
| Declared deed value | 630 ETH (315 ETH per right; declared valuation, not held ETH) |
| Commitment period | 730 days |
| Settlement beneficiary | Ballet `0xc82A…46cf` |
| Funding provider | **Not yet confirmed** |

## Which address is providing the funding?

**Neither the Escrow owner nor any separate lender is confirmed yet.** Live
reads at block 26,744,348:

| Address | ETH | WETH | USDC | aWETH | Aave collateral / debt |
| --- | --- | --- | --- | --- | --- |
| Escrow owner `0x3f32…4912` | **0.000001585236387** | 0 | **0** | 0 | 0 / 0 |
| Ballet `0xc82A…46cf` | 0.023384 | 0 | **1.324975** | 0 | 0 / 0 |
| Old EWBMintingRightsVault `0x2E4C…2738D` | 0 | 0 | 0 | 0 | 0 / 0 |
| EWBDeltaNeutralVault `0x173e…C12D` | 0 | 0 | 0 | 0 | 0 / 0 |
| Escrow `0x056C…630D` | 0 | 0 | **0** | 0 | 0 / 0 |

* `0x3f32…4912` is the Escrow owner and creator EOA (developer on the Escrow
  is Ballet). It holds only **0.000001585236387 ETH** (1,585,236,387,000 wei;
  the earlier "1,585 ETH" figure was a decimal misread), **0 USDC** and no
  Aave position. Coin history shows it was funded with small gas amounts from
  Binance hot wallets (0.00283935 ETH at block 25,465,650; 0.00957281 ETH at
  block 25,465,827; 0.01176515 ETH at block 25,468,661) plus a small MetaMask
  gas-station/swap top-up (net +0.00198116 ETH at block 25,485,815), spent on
  contract deployments, with 0.001887376933372288 ETH sent out at block
  25,485,900. It would have to be funded in USDC to be the lender; the Escrow
  itself cannot approve the bridge (no `approve` selector in its bytecode).
* Ballet has **0** Aave collateral and **0** debt; its only credit signal is
  the existing Aave delegation `borrowAllowance(Ballet → 0x2E4C…) = 10,000
  USDC`. That is a borrowing permission on the old deployed route, not a USDC
  balance and not a commitment to the new bridge.
* No USDC allowance exists from Ballet or `0x3f32…4912` to the old bridge
  (`0xb414…BA57`); allowance to the new bridge cannot exist until it is deployed.

**Recommended answer:** name a **separate lender address** as `fundingAddress`.
It must hold at least 10,000 USDC and approve `EWBCreditBridge` after the
bridge address is fixed. Settlement beneficiary stays Ballet. Keep the Escrow
unchanged.

## What can be drawn right now?

**Nothing through the new deed bridge.** `EWBCreditBridge` is undeployed, the
deed vault and authority are undeployed (all predicted addresses have 0 bytes
of code), no lock over #761/#871 exists on the new vault, and no `fundingAddress`
or allowance is configured. Do not send funds to the bridge or predicted
addresses.

The only older on-chain borrowing route is the existing
`EWBMintingRightsVault 0x2E4C…2738D` with the old bridge `0xb414…BA57`. Its
Aave position has 0 collateral and 0 debt, so a draw there also needs WETH
collateral supplied to Aave on behalf of the borrowing account first; the
10,000 USDC delegation from Ballet alone unlocks no liquidity. That route is
not the new deed-gated facility and does not use the 630 ETH deed face.

## Steps to draw 10,000 USDC through the new bridge (after certification)

1. **Complete certification and choose the funding address.** Green CI, fork
   verification, independent frozen-file policy approval, and a named lender
   with 10,000 USDC are prerequisites.
2. **Deploy the deed set (15 Ballet transactions, nonce 714 at last read) and
   `EWBCreditBridge`.** Verify every source. All configuration is owner-only
   and refused while debt is outstanding.
3. **Configure the bridge:**
   * `setVault(EWBUnmintedRightsVault)`
   * `setOracle(...)` — must agree with the vault oracle and the vesting/tier
     floor rules; a floor more than 5% from the 315 ETH per-right face reverts
     `PriceDeviation`
   * `setUsdc(USDC)`
   * `setFundingAddress(lender)`
   * `setLtvBps`, `setMaxPerLockUsdc`, `setTermSeconds` (set 730 days to match
     the commitment if that is the agreed bridge term)
   * `setDeedAuthority(EWBMintingRightsAuthority)` (one-time; authority
     `vault()` must equal the bridge vault)
4. **Create and bind the deed lock.** Ballet calls `lockDeedRights([761,871], …,
   expiry ≥ now + 730 days)` (returns lockId 1), approves the deed for both
   rights, and calls `bindLock(1, deedId)`. Confirm
   `authority.enforcedFor(1, now)` is true.
5. **Fund the lender and approve the bridge.** The lender obtains ≥10,000 USDC
   (or, if Aave is the funding route, first supplies eligible WETH collateral
   and obtains a valid USDC credit delegation / draw so USDC is in the lender
   account). The lender calls
   `USDC.approve(bridgeAddress, 10_000_000000)`.
6. **Draw.** The bridge owner calls
   `finance(1, borrower = Ballet 0xc82A…46cf, 10_000e6)`. In one transaction
   the bridge checks the enabled deed for lock 1, lock activity and expiry,
   oracle valuation/deviation, LTV and per-lock cap, then calls
   `USDC.transferFrom(lender, Ballet, 10_000e6)` and records the loan
   (`outstandingByLock[1] = 10_000e6`, due date = now + term).
7. **Repay and release.** The borrower approves the bridge and calls
   `repay(loanId, amountUsdc)` (or owner `repayFor`). Ballet's
   `authority.release()` requires expiry, zero WETH debt, and a readable zero
   `outstandingByLock(1)`; the vault then permits unlock.

## If Aave is the funding route

Aave is not part of `EWBCreditBridge`. If the lender's USDC comes from Aave,
that borrow must happen separately: the account carrying the debt needs funded
eligible collateral (WETH supplied on its behalf), a valid credit delegation
for the delegatee, and health factor at or above 2.0. At block 26,744,348 the
Aave positions of Ballet, `0x3f32…4912`, `0x2E4C…2738D`, `0x173e…C12D` and the
Escrow all read collateral 0, debt 0, available 0. The 630 ETH deed face is not
Aave collateral and unlocks no Aave liquidity by itself.

## Still needed before any money moves

* Certified bridge and deed deployment (Ballet signature; reconfirm nonce 714
  and bytecode at signing).
* Named lender address and its funding source.
* Lender USDC balance ≥ 10,000 USDC and allowance to the deployed bridge.
* Confirmed oracle floor input for the 315 ETH per-right face.
* Decision on which bridge term (730 days vs the bridge default 365 days) and
  borrower address Ballet.
