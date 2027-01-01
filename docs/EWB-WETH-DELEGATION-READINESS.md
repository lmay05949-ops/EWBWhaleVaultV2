# Aave V3 WETH credit-delegation handshake — deployment readiness

Commit `d4009f7`: forge **178 passed, 0 failed, 3 skipped** (includes the 7 new
`EWBAaveWethDelegationTest` tests); compile, build, preflight and
broadcast-context green. Nothing deployed, nothing signed.

## What was added

`deed-credit-handshake/contracts/EWBAaveWethDelegation.sol` — a separate
contract; the 10,000 USDC route in `EWBRouteOneFundingWrapper` is untouched.

- Lock **ID 2**, tokens **636 / 640**, recorded face **630 ETH** (checked live
  on the clone `0x7B9f…9A08`), zero expiry allowed, both tokens must be held by
  Ballet.
- No fixed WETH facility cap. Each `draw(amount)` is bounded by the **live**
  `borrowAllowance(creditor, contract)` on the WETH variable debt token, the
  WETH reserve liquidity (`WETH.balanceOf(aWETH)`), Aave borrowing capacity and
  the **1.5 health-factor floor before and after**.
- `acceptDeed(bytes32 deedHash)` is creditor-only and must be called before any
  draw — the explicit creditor acceptance of the deed (hash
  `0x36313309a16912a3c87783e3fa178114e30e3ced6e7e3913385e376f05fb3252`).
- Borrowed WETH is forwarded **only to Ballet**; the balance delta is asserted
  and the allowance must be consumed.
- `readiness()` view for a page: accepted, allowance, liquidity, HF, price, deed.

## Deployment inputs

Constructor: `(weth, pool, debtToken, aWeth, aaveOracle, whale, nft, creditor)` —
`weth 0xC02a…6Cc2`, `pool 0x8787…A4E2`, `debtToken 0xeA51…0fFE` (WETH
variable debt), `aWETH 0x4d5F…14E8`, `aaveOracle 0x5458…a0C2`, `whale` = the
clone `0x7B9f…9A08`, `nft 0x0c06…e3A4`, `creditor` = the lender (not Ballet).

## Before Mainnet

1. A creditor is named and funds the WETH collateral on Aave, then calls
   `approveDelegation(delegationContract, amount)` on the WETH debt token.
2. The deed is signed by Ballet and accepted on chain by the creditor.
3. No legal enforcement contract exists yet: the deed is contractual; the
   contract checks lock/face/token ownership, not the deed text.
