# The delegated draw: which account owns the Aave debt

Read-only architecture decision record, 2026-12-16. Nothing deployed or called;
every statement is from `contracts/`, `abi/` and the documents named.

## 1. The decision the system has to make

A delegated draw needs three roles assigned apart, and that separation has to live
in the **deployed contracts**, not only in documentation:

| Role | Account | What must be true on chain |
| --- | --- | --- |
| Owner of the Aave debt (`onBehalfOf`) | **The delegator** — the account that holds the collateral | supplies WETH to the Pool on its own behalf (`supply(WETH, amount, delegator, 0)`); its `getUserAccountData` carries the collateral and the debt; the health factor and Aave's liquidation stand on it |
| Executor of the borrowing transaction (`msg.sender`) | **The delegatee** | calls `Pool.borrow(USDC, amount, 2, 0, delegator)`; it holds the one delegation the delegator signed: `approveDelegation(delegatee, amount)` on the USDC variable debt token `0x72E9…D004` |
| Recipient of the borrowed USDC | **The delegatee** | the Pool pays `msg.sender`, so the USDC lands in the delegatee, not the delegator |
| Repayer | whoever the agreement names | `repay(USDC, amount, 2, delegator)` is any-payer on Aave; the EWB system must name who pays, and from what |
| Seizure and default | Aave's own liquidation on the delegator's collateral; EWB's `seize` is a flag on its own lien | no EWB function moves Aave's collateral; any EWB-level settlement is a deployed, authorised rule, not a page |

## 2. What the prototype already has, and what it lacks

`contracts/EWBDrawdownVault.sol` — **a prototype only: no Mainnet address, not
deployed**:

- `borrowUSDCFor(address onBehalfOf, uint256 amountUSDC)` is `onlyOwner
  nonReentrant`. If `onBehalfOf != address(this)` it reads
  `usdcDebt.borrowAllowance(onBehalfOf, address(this))` and reverts
  `DelegationMissing(onBehalfOf, allowance, amountUSDC)`, then calls
  `_borrow(onBehalfOf, 0, amountUSDC)`, which reads the health factor on
  `onBehalfOf` before and after, against `MIN_HEALTH_FACTOR = 1.5e18` and
  `collateralBase == 0 → NoCollateral`.
- So the prototype has the **right separation**: the caller is the vault (which
  receives the USDC), the debt is on `onBehalfOf` (the delegator), and the
  delegation runs from the delegator to the vault. No other contract in the
  repository has that shape.

What it lacks:

- **a Mainnet address and a deployment** — it is not deployed;
- **a delegatee caller**: `onlyOwner` means the owner must call it, so
  `0x2E4C…2738D` cannot call it on another account's behalf;
- **a repayment leg for the delegator's debt**: `repayUSDC` repays only
  `usdcDebt.balanceOf(address(this))` to `address(this)`; nothing repays a debt
  booked on the delegator;
- **a default and seizure rule** for the delegator's side beyond the 1.5 floor;
- **a renewal rule within the 10,000 USDC project cap**: `borrowAllowance` is a
  ceiling the draw consumes, so a later draw needs allowance remaining or a
  fresh `approveDelegation`.

## 3. Acceptance criteria for a deployed implementation (Mainnet-fork tests)

- **A. Collateral and owner.** `supply(WETH, X, delegator, 0)` from the delegator;
  the delegator's aWETH > 0 and `getUserAccountData(delegator)` collateral > 0.
- **B. Delegation.** `approveDelegation(delegatee, amount)` signed by the
  delegator on `0x72E9…D004`; `borrowAllowance(delegator, delegatee)` reads
  `amount`.
- **C. Draw.** `Pool.borrow(USDC, amount, 2, 0, delegator)` sent by the delegatee
  succeeds; the delegator's debt increases by `amount`; the delegatee's USDC
  increases by `amount` and the delegator's USDC is unchanged; the delegator's
  health factor is at or above 1.5 (the vault floor) and above 1 (Aave's own);
  `borrowAllowance(delegator, delegatee)` decreases by `amount`.
- **D. Negative cases.** With no delegation the draw reverts; with a delegation
  below the amount it reverts; with collateral 0 on the delegator it reverts at
  Aave's own check; a draw above the 10,000 USDC cap is not built.
- **E. Repayment.** `repay(USDC, amount, 2, delegator)` from the payer the
  agreement names reduces the delegator's debt; the agreement names the payer
  and the default rule.
- **F. Seizure.** On default, Aave's own liquidation on the delegator's
  collateral follows Aave's rules; no EWB function moves that collateral; EWB's
  `seize` stays a flag on its own lien unless a deployed, authorised settlement
  rule says otherwise; the treatment of surplus ETH is defined.
- **G. Limits.** Tokens 636 and 640 never appear in any call; no 1:1 ETH/USDC
  assumption — the valuation comes from the oracle.

## 4. Status

- **Nothing is deployed.** No repository contract implements the delegated draw
  except the undeployed prototype.
- Three read-only checks are outstanding: the debt token address, the
  `borrowAllowance` for the intended delegator, and the deployed borrowing
  function's `onBehalfOf` (`ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md`).
- **No borrowing allowance should be authorised before the `onBehalfOf` mismatch
  is resolved.** Release remains blocked.


## 5. Review confirmation and release gate

Review confirmation, 2026-12-16:

- The account roles above are distinct: the delegator supplies collateral and owns
  the Aave debt; the delegatee executes the draw and receives the USDC; the
  repayment payer and EWB default treatment must be specified in deployed code
  and the governing agreement.
- The repository prototype demonstrates part of the intended separation, but is
  not production-ready: it is undeployed, `onlyOwner` prevents the intended
  delegatee flow, the vault receives the USDC, and its `repayUSDC` function
  repays only the vault's own debt.
- The 30% figure remains a design limit, not available or confirmed borrowable
  credit. A zero allowance in recorded rows is not proof about unqueried
  delegator/delegatee pairs; the external delegatee's Aave position remains
  unknown unless read on chain.
- The three read-only checks remain outstanding:
  1. Compare the configured USDC variable debt token with
     `Pool.getReserveData(USDC).variableDebtTokenAddress`.
  2. Read `borrowAllowance(delegator, delegatee)` for the actual intended pair.
  3. Inspect the deployed borrowing path and confirm its `onBehalfOf` argument.
- No delegation approval or borrowing should be authorised until the
  `onBehalfOf` mismatch is resolved and the three checks are recorded.
  **Release remains blocked.**

No contract change, deployment, transaction, or on-chain read is represented
by this review confirmation. The implementation decision follows only after
the read-only checks; any deployed implementation must pass the fork-test
acceptance criteria in §3.
