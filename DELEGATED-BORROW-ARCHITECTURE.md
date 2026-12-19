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

- **This is the selected architecture** (GitHub issue #1, Route 2 — Whale Vault /
  ERC-6551 delegated Aave borrow). `AAVE-6551-PATH.md` carries the reconciled
  order: the delegator is the **ERC-6551 token-bound account**, which holds the
  WETH collateral and is `onBehalfOf`; the delegatee is a separate contract that
  calls `Pool.borrow(USDC, amount, 2, 0, account)` and receives the USDC. The
  earlier self-borrow draft (the account borrowing for itself with no delegation)
  is withdrawn.
- **Nothing is deployed.** No repository contract implements the delegated draw
  except two source prototypes: `EWBDrawdownDelegatee` (in this repository,
  `borrowFor`/`repayFor`, fork-tested but undeployed) and `EWBDrawdownVault` in
  `EWB-Lock-Adapter` (undeployed, `onlyOwner`, and no repayment leg for the
  delegator's debt).
- Three read-only checks are now recorded in `ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md`
  §5 (block `26666285`): the reserve's variable debt token address is confirmed
  as `0x72e95b8931767c79ba4eee721354d6e99a61d004`; all six recorded
  `borrowAllowance` rows read 0 (the account's pair is not readable until an
  implementation is deployed); and the deployed `borrowUSDC` still names
  `onBehalfOf = address(this)`.
- **No borrowing allowance should be authorised before the `onBehalfOf` mismatch
  is resolved.** The ERC-6551 account also has no implementation address yet
  (`ERC6551-PREPARE.md` step 0), so its address cannot be derived. Release
  remains blocked.

## 5. Review confirmation and release gate

Review confirmation, 2026-12-16; the three read-only checks were taken on
2026-12-19 at block `26666285` (`ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md` §5):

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
- The three read-only checks:
  1. **Recorded.** `Pool.getReserveData(USDC).variableDebtTokenAddress` is
     `0x72e95b8931767c79ba4eee721354d6e99a61d004`, the address recorded for
     the USDC variable debt token (the earlier 39-hex rendering was a typo).
  2. **Recorded for the six existing pairs, all 0.** The ERC-6551
     account/delegatee pair cannot be read until an implementation is deployed
     and the account exists.
  3. **Recorded.** The deployed `EWBMintingRightsVault.borrowUSDC` passes
     `onBehalfOf = address(this)`; the selected delegated call is
     `Pool.borrow(USDC, amount, 2, 0, account)` sent by the delegatee, and the
     delegatee shape (`EWBDrawdownVault.borrowUSDCFor`) is not deployed.
- No delegation approval or borrowing should be authorised until the
  `onBehalfOf` mismatch is resolved by a deployed delegatee path and the
  account/delegatee allowance is read. **Release remains blocked.**

No contract deployment, transaction, or on-chain write is represented by this
review confirmation. Any deployed implementation must pass the fork-test
acceptance criteria in §3 and the fork test in `test/EWB6551.t.sol`.
