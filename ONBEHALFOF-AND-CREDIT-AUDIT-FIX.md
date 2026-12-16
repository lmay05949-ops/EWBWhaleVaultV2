# Audit fix: the `onBehalfOf` account, and the three readings before the 30% line is called credit

Read-only audit fix, 2026-12-16, against `contracts/` and `abi/` as committed and
the live page's own reads at 2026-12-14 17:55 UTC (block 26630146). Nothing was
deployed or called, and no new read was taken for this.

## 1. The discrepancy, stated

- **The right check.** `borrowAllowance(delegator, delegatee)` on the USDC
  variable debt token `0x72E95b8931767C79bA4eE721354d6E99a61D004` is the correct
  kind of check for an Aave credit delegation.
- **What the deployed vault actually does.** `EWBMintingRightsVault.borrowUSDC`
  (verified source, Sourcify matchId 47187606) passes `onBehalfOf = address(this)`
  — the vault itself, not a delegator. Aave's variable debt token skips
  `_decreaseBorrowAllowance` when `user == onBehalfOf`, so **a delegation is
  never consulted on that path**. The debt would land on the vault's own account,
  which reads collateral 0 (`getUserAccountData`), so it reverts at Aave's own
  collateral gate first.
- **So the proposed arrangement is not established.** For the delegatee
  `0x2E4C…2738D` to draw against a delegator, the draw has to be
  `Pool.borrow(USDC, amount, 2, 0, delegator)` **sent by the delegatee** (so the
  USDC reaches the delegatee, since the Pool pays `msg.sender`), the delegator
  has to have signed `approveDelegation(delegatee, amount)` for that caller, and
  the delegator's own account has to hold the collateral. None of that is in the
  deployed vault's `borrowUSDC`.
- **The one implementation that takes another account** is the prototype
  `contracts/EWBDrawdownVault.sol` (`borrowUSDCFor(address,uint256)`, onlyOwner,
  nonReentrant, `borrowAllowance` read first). It has no Mainnet address and is
  not deployed (`EWB-USDC-Borrow-Simulation.json`).
- No deployed function in the recorded ABIs gives `0x2E4C…2738D` a borrow on
  another account's behalf. A new function is a new deployment, a new audit and
  the owner's decision — not a repository edit.

## 2. What the 30% line is, and is not

| Claim | The record |
| --- | --- |
| Designed LTV: bridge `ltvBps` 3,000 on the 630 ETH recorded face | **189 WETH nominal — a design maximum** |
| Verified EWB borrowing allowance | **0** — the six recorded `borrowAllowance` rows all read 0 (USDC and WETH) |
| EWB Aave collateral | **0** on the three EWB accounts |
| EWB debt drawn | **0** |
| Confirmed borrowable credit | **not established** |
| External delegatee position | **unknown** — the vault's own USDC debt and Aave position were never read |

So the documents support the **debt-backed-by-design** description. They do not
support calling the 30% credit line operational, or claiming that the delegatee
can draw it.

## 3. The three verifications, in order — all read-only

1. **Is `0x72E9…D004` the correct USDC variable debt token on Ethereum
   Mainnet?** Read the Aave v3 Pool `0x8787…4A4E2`'s `getReserveData(USDC)` and
   its `variableDebtTokenAddress` (or show the reserve in Aave's own app) and
   compare it with this address. The repository records the address from
   `.github/workflows/live-readings.yml` (`USDC_V_TOKEN`) and the token's recorded
   ABI; a comparison confirms the address, and `name()` reads "Aave Ethereum
   Variable Debt USDC" with version "1".
2. **What does `borrowAllowance(intendedDelegator, 0x2E4C…2738D)` read on that
   token?** The record carries rows only for pairs among the owner wallet
   `0xc82A…46cf`, the delta vault `0x173e…C12D` and the delegatee
   `0x2E4C…2738D` — all **0**. Allowance for any other delegator is not in the
   record and must be read before it is relied on.
3. **What does the deployed borrowing function name as `onBehalfOf`?** The
   verified `EWBMintingRightsVault.borrowUSDC` names `address(this)` (matchId
   47187606). The recorded ABI lists no other borrowing function on that
   address; `borrowUSDCFor(address,uint256)` exists only in the prototype. If a
   new deployment is claimed, its source and selectors have to be read, not
   assumed.

## 4. Audit fix applied

- The 30% line is qualified as a **designed maximum** in every document that
  states it: `ECOSYSTEM-LEVERAGE-AND-FLOOR.md`, `WHOLE-SYSTEM-END-TO-END.md`
  and the README row.
- The `onBehalfOf` mismatch is recorded as an open discrepancy: a delegation to
  `0x2E4C…2738D` cannot be used by the deployed `borrowUSDC`.
- Resolve the `onBehalfOf` mismatch **before** authorising any borrowing
  allowance, and do not call the 30% line usable credit until the three readings
  above are done.
