# Going through Aave, from the ERC-6551 account

Read-only plan. Nothing below is sent: every step is a call the **holder of the
bound token** signs, through the account's `execute(to, value, data, 0)`.

## 0. The one structural fact that decides the order

Aave books the debt on `onBehalfOf` and checks collateral on that same account.
So **the account that supplies WETH must be the account named as `onBehalfOf`** —
which is the ERC-6551 account itself. Nothing else in this system holds
collateral: the delegatee `0x2E4C…`, the delta vault `0x173e…` and the wallet all
read `0 0 0 0 0 max`.

The addresses, fixed:

| Contract | Address |
| --- | --- |
| Aave v3 Pool | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| USDC variable debt token | `0x72E95b8931767C79bA4eE721354d6E99a61D004` |
| aWETH | `0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8` |

## 1. The six calls, in order, each `execute(...)` from the holder

| # | `to` | `value` | `data` | What it does |
| --- | --- | --- | --- | --- |
| 1 | WETH | the ETH | `deposit()` `0xd0e30db0` | wraps the account's ETH |
| 2 | WETH | 0 | `approve(Pool, amount)` `0x095ea7b3` | allowance to the Pool |
| 3 | Pool | 0 | `supply(WETH, amount, account, 0)` `0x617ba037` | collateral, on the account |
| 4 | debt token | 0 | `approveDelegation(delegatee, 5000000000)` `0xc04a8a10` | the delegation, sign-only |
| 5 | Pool | 0 | `borrow(USDC, 5000000000, 2, 0, account)` `0xa415bcad` | the draw; **USDC goes to `msg.sender` = the account** |
| 6 | USDC | 0 | `approve(router, amount)` then a swap to WETH | a router address the repository does not hold |

Then `WETH.withdraw(amount)` (`0x2e1a7d4d`) turns the WETH into ETH in the
account, and `execute(wallet, amount, "", 0)` sends it to the wallet.

**Step 5 is the one that keeps the USDC in the account.** Aave pays the caller,
and here the caller is the account itself — so no forwarding step is needed, which
is what the minting vault's route lacked.

## 2. The numbers, and which trade first binds

- **5,000 USDC** (the page's payload) needs **4.2305 WETH** at the 8,100 bps LTV
  bound, or **6.1181 WETH** at the 1.5 health floor.
- **10,000 USDC** (the cap) needs about **8.46 WETH** at the LTV bound or
  **12.24 WETH** at the floor — 5,000 × 2.
- **630 ETH** of ring-fenced face would carry **510.3 ETH** of credit at 8,100 bps
  and **352.8 ETH** at the 1.5 floor — far more than the 10,000 USDC cap, so the
  cap is the limit that binds, and **6.1181 WETH** covers the whole 5,000.
- **USDC's own LTV is 0**: supplying USDC gives no borrowing power. Only WETH
  carries the collateral, and the borrow is USDC against it.

## 3. The four things that block it today

1. **The account holds no ETH.** It is new, and its `receive()` accepts — so the
   ring-fence's ETH has to reach the account first, and the fence's own rule is
   `balance <= lockedFaceETH`.
2. **`EWBRingFence6551.withdrawLock` pays the holder, not the account**, and the
   audit's H-1/H-2 strand ETH. The ETH has to go into the account, not out of the
   fence, for step 1 above.
3. **The delegation is 0.** `borrowAllowance(account, delegatee)` reads 0 until
   step 4 is sent; and step 5 can be called by the account without a delegation
   at all.
4. **The implementation address** for the ERC-6551 account does not exist yet —
   see `ERC6551-PREPARE.md` step 0.

So the route is real and its order is fixed: **fence → account → WETH → supply →
borrow → ETH in the wallet**, and the only call that moves a value is the holder's
`execute` for each step.
