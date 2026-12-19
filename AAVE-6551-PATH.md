# Going through Aave from the ERC-6551 account — the one selected route

Read-only plan. Nothing below is sent: every step is a call the holder of the
bound token or the delegatee signs, through the account's own `execute(...)` where
the account is the caller, and through the delegatee where the delegatee is the
caller.

## 0. The one architecture (reconciled)

There is one route, not two:

- the **ERC-6551 token-bound account** holds the WETH collateral and is the
  **delegator** and Aave's `onBehalfOf`;
- a **delegatee** is a separate contract that holds the delegation from that
  account and calls `Pool.borrow(USDC, amount, 2, 0, account)`;
- the Pool pays `msg.sender`, so the **USDC lands in the delegatee**, not in the
  account and not in the wallet.

The delegated draw is the selected route (GitHub issue #1, "Route 2 — Whale
Vault / ERC-6551 delegated Aave borrow"). The self-borrow described in an
earlier draft of this note — the account supplying WETH and borrowing for itself,
with no delegation — is **not** the selected route and is not relied on.

The deployed `EWBMintingRightsVault.borrowUSDC` at `0x2E4C…2738D` is also **not**
this delegatee: its verified source passes `onBehalfOf = address(this)` (its own
account), so a delegation held by it is never consulted. The source prototype
`contracts/EWBDrawdownDelegatee.sol` now implements the delegatee shape
(`borrowFor` reads `borrowAllowance`, collateral and the 1.5 floor, then calls
`Pool.borrow(USDC, amount, 2, 0, onBehalfOf)`; `repayFor` repays the delegator's
debt from the delegatee's USDC), and `test/EWBDrawdownDelegatee.t.sol` exercises
it on a Mainnet fork — borrow, repayment, zero allowance, no collateral and the
health floor. It is **source only, not deployed**: no new deployment is claimed
or authorised here. `EWBDrawdownVault` in `EWB-Lock-Adapter` remains undeployed.

## 1. The accounts, fixed

| Contract | Address |
| --- | --- |
| Aave v3 Pool | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| USDC variable debt token | `0x72e95b8931767c79ba4eee721354d6e99a61d004` |
| aWETH | `0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8` |

The USDC variable debt token address was read from
`Pool.getReserveData(USDC)` at block `26666285` on 2026-12-19 (the reserve's
`variableDebtTokenAddress` word), and its `name()` answered "Aave Ethereum
Variable Debt USDC". The earlier record carried a 39-hex-digit rendering of the
same address in some documents; that typo is corrected here and in
`contracts/EWBSignOnlyUSDC.sol`.

## 2. The order, and who calls each step

The ERC-6551 account is the delegator, supplies the WETH collateral, and is
Aave's `onBehalfOf`. The holder of the bound token signs each `execute` call on
the account. The delegatee executes the borrow.

| # | `to` | `value` | `data` | Who calls | What it does |
| --- | --- | --- | --- | --- | --- |
| 1 | WETH | the ETH | `deposit()` `0xd0e30db0` | the account via `execute` from the holder | wraps the account's ETH |
| 2 | WETH | 0 | `approve(Pool, amount)` `0x095ea7b3` | the account via `execute` from the holder | allowance to the Pool |
| 3 | Pool | 0 | `supply(WETH, amount, account, 0)` `0x617ba037` | the account via `execute` from the holder | collateral, on the delegator account |
| 4 | debt token | 0 | `approveDelegation(delegatee, 5000000000)` `0xc04a8a10` | the account via `execute` from the holder | the credit delegation to the delegatee |
| 5 | Pool | 0 | `borrow(USDC, 5000000000, 2, 0, account)` `0xa415bcad` | **the delegatee** (not the account) | the draw; **USDC goes to `msg.sender` = the delegatee** |

Step 3 must be on the account that is named as `onBehalfOf` in step 5. Step 4
must be signed by that same account, naming the delegatee that will send step 5.
The delegation is only consulted when `msg.sender` (the delegatee) differs from
`onBehalfOf` (the account); here it does, so the delegation is required.

After step 5, the USDC is in the delegatee. Turning it into ETH in the wallet
needs a delegatee-side step the repository does not yet deploy: no function on
`0x2E4C…2738D` forwards borrowed USDC, and `EWBDrawdownVault` has no deployed
address. That gap is outstanding, not a completed path.

## 3. The numbers, and which trade first binds

- **5,000 USDC** (the page's payload) needs **4.2305 WETH** at the 8,100 bps LTV
  bound, or **6.1181 WETH** at the 1.5 health floor.
- **10,000 USDC** (the cap) needs about **8.46 WETH** at the LTV bound or
  **12.24 WETH** at the floor — 5,000 × 2.
- **630 ETH** of ring-fenced face would carry **510.3 ETH** of credit at 8,100 bps
  and **352.8 ETH** at the 1.5 floor — far more than the 10,000 USDC cap, so the
  cap is the limit that binds, and **6.1181 WETH** covers the whole 5,000.
- **USDC's own LTV is 0**: supplying USDC gives no borrowing power. Only WETH
  carries the collateral, and the borrow is USDC against it.

## 4. The things that block it today

1. **The account holds no ETH.** It is new, and its `receive()` accepts — so the
   ring-fence's ETH has to reach the account first. `withdrawLock` now pays the
   lock's ERC-6551 account (not the holder's EOA), so that ETH arrives in the
   account; the holder can then call `execute` for steps 1–4.
2. **The delegation is 0.** `borrowAllowance(account, delegatee)` reads 0 until
   step 4 is sent. The six recorded rows among the owner wallet, the delta vault
   and `0x2E4C…2738D` all read 0 at block `26666285`; the account/delegatee pair
   cannot be read until the account and the delegatee have addresses on chain.
3. **The delegatee is not deployed.** No deployed contract has a function that
   calls `borrow(USDC, amount, 2, 0, account)` as `msg.sender` for another
   account; `EWBMintingRightsVault.borrowUSDC` names itself, and
   `EWBDrawdownVault` has no Mainnet address.
4. **The implementation address** for the ERC-6551 account does not exist yet —
   see `ERC6551-PREPARE.md` step 0. Until it is deployed and verified, the
   account address cannot be derived and no account can be created.

So the route is fixed as **fence → account → WETH → supply → delegation →
delegatee borrow**, and the only calls that move value are the holder's `execute`
steps and the delegatee's `borrow`.
