# Wrapper sign-off sheet — delegator/delegatee WETH→USDC swap to Ballet

Status: **HOLD_ACTIVE**, unsigned. Signing mode: **Etherscan only** — Ballet
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` signs every transaction in the
Etherscan UI with their own wallet. No private key, seed phrase or API key is
stored in this repository. Nothing here is signed, deployed or broadcast.

Machine-readable payload: `deploy/usdc-deed-unsigned-txs.json` (also listed as
sign-only set 4 in `deploy/verification/etherscan-package.json`).

## The deal

The wrapper is `EWBAaveDrawdownBridge` (source `contracts/EWBAaveDrawdownBridge.sol`,
creation `deploy/creation-bytecode/EWBAaveDrawdownBridge.hex`). The delegator is
the Aave account that supplies the WETH collateral and delegates WETH borrowing
on the WETH variable debt token `0xeA51…0fFE` to the wrapper; the wrapper
(delegatee) borrows WETH on the delegator's behalf, swaps it on the fixed
Uniswap V3 0.05 % WETH/USDC pool (router `0xE592…1564`, pool `0x88e6…5640`) with
an exact USDC minimum and deadline, and sends the USDC to Ballet's wallet.

The draw is underwritten against the deed and enforced on chain: the wrapper is
the recorder of `EWBMintingRightsAuthority`, every draw needs
`enforced(now)` (both rights still unminted, bound accounts approved, lock
active), the authority cap 315 WETH is half the 630 ETH deed face, and the
deed cannot be released or unlocked while the recorded debt stands. Health
factor is checked `>= 2.0` before and after each borrow. Any failure reverts
the borrow, swap and draw record atomically.

## Who signs

- **Ballet** signs the 29 transactions below in order (nonces from the live
  pending nonce; predicted at nonce 715). Ballet is the provider by default,
  so the Aave position setup is in the same sequence.
- To use a separate delegator, rebuild with `PROVIDER=0x…` before signing (the
  provider is immutable in the wrapper constructor, so the address must be
  final before step 16):

  ```
  PROVIDER=0x<delegator> node scripts/build-usdc-deed-payload.mjs
  ```

  The delegator then signs its own four setup calls (approve Pool 800 WETH,
  supply 800 WETH on its behalf, `setUserEMode(0)`,
  `approveDelegation(wrapper, 315 WETH)`) before the first `drawUSDC`.

## The 29 transactions (Ballet)

| # | Nonce | Call | Notes |
| --- | --- | --- | --- |
| 1 | 715 | CREATE `EWBUnmintedDeedAccount` | predicted `0xcDB004aE…9c7f` |
| 2 | 716 | CREATE `EWBUnmintedRightsVault(oracle)` | predicted `0x70878369…8eD3` |
| 3 | 717 | CREATE `EWBMintingRightsAuthority(implementation, vault)` | predicted `0xA4a8080A…fd85` |
| 4–5 | 718–719 | `createAccount` #761 / #871 | ERC-6551 registry |
| 6 | 720 | `setImplementationApproval(implementation, true)` | |
| 7–8 | 721–722 | `setAuthority(761)` / `(871)` | |
| 9–10 | 723–724 | `configureDeedRole(authority, Ballet)` | both accounts |
| 11 | 725 | `vault.setDeedAuthority(authority)` | |
| 12 | 726 | `vault.lockDeedRights([761,871], purpose, expiry)` | calldata filled, expiry `1867017600` (override `EXPIRY`) |
| 13–14 | 727–728 | `approveDeedByController(deedId, 761)` / `(871)` | |
| 15 | 729 | `bindLock(1, deedId)` | deed enforced |
| 16 | 730 | CREATE `EWBAaveDrawdownBridge(provider, implementation, authority)` | predicted `0x0cce6d43…fbce`; provider = Ballet by default |
| 17 | 731 | `authority.setRecorder(bridge)` | |
| 18 | 732 | `authority.setFacilityCap(315 WETH)` | half the deed face |
| 19 | 733 | `bridge.setLifetimeCap(315 WETH)` | |
| 20 | 734 | `WETH.approve(Pool, 800 WETH)` | Ballet Aave setup |
| 21 | 735 | `Pool.supply(WETH, 800 WETH, Ballet, 0)` | collateral supplied |
| 22 | 736 | `Pool.setUserEMode(0)` | |
| 23 | 737 | `WETH_DEBT.approveDelegation(bridge, 315 WETH)` | the handshake |
| 24 | 738 | `bridge.setDrawLimit(6.18 WETH)` | stage 1 |
| 25 | 739 | `bridge.drawUSDC(6.18 WETH, 10000000000, 1814400000)` | 10,000 USDC min to Ballet |
| 26 | 740 | `bridge.setDrawLimit(67.92 WETH)` | stage 2 |
| 27 | 741 | `bridge.drawUSDC(61.74 WETH, 100000000000, 1814400000)` | 100,000 USDC min to Ballet |
| 28 | 742 | `bridge.setDrawLimit(314.86 WETH)` | stage 3 |
| 29 | 743 | `bridge.drawUSDC(246.94 WETH, 400000000000, 1814400000)` | 400,000 USDC min to Ballet |

Only stage 1 (steps 24–25) should be signed first; stages 2 and 3 are signed
after on-chain verification of the prior stage.

## Verification of the deployed contracts

Etherscan Verify & Publish → **Solidity (Standard-Json-Input)**, compiler
0.8.19, optimizer 200, evmVersion paris, viaIR false, metadata `bytecodeHash:
ipfs`:

| Contract | Standard-Json input | Constructor arguments |
| --- | --- | --- |
| `EWBUnmintedDeedAccount` | `deploy/verification/EWBUnmintedDeedAccount.standard.json` | none |
| `EWBUnmintedRightsVault` | `deploy/verification/EWBUnmintedRightsVault.standard.json` | `oracle = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` |
| `EWBMintingRightsAuthority` | `deploy/verification/EWBMintingRightsAuthority.standard.json` | `implementation = 0xcDB004aE…9c7f`, `vault = 0x70878369…8eD3` |
| `EWBAaveDrawdownBridge` | `deploy/verification/EWBAaveDrawdownBridge.standard.json` | `provider` (Ballet or the delegator), `implementation`, `authority` |

The wrapper's ABI-encoded arguments for the default Ballet provider are in
`deploy/verification/etherscan-package.json`; for a separate delegator,
rebuild the payload and use the `args` of step 16.

## Pre-sign checks

- Read Ballet's pending nonce immediately before signing; a different nonce
  changes every predicted address and the wrapper calldata.
- The provider must hold 800 WETH and the USDC pool must show depth for the
  stage minimum before each `drawUSDC`.
- `deadline` `1814400000` (2027-07-01) and lock `expiry` `1867017600`
  (2029-03-01) must be in the future; override with `DEADLINE` / `EXPIRY` in
  the builder and rebuild if signing later.
- After each stage verify Ballet's USDC balance rose by at least the minimum,
  `authority.drawnWeth()` and `bridge.drawnWeth()` equal the cumulative WETH
  drawn, and the provider's health factor is `>= 2.0` (projected 2.134 after
  all three stages).

Repay path: repay the WETH debt on behalf of the provider (`Pool.repay(WETH,
amount, 2, provider)`), which clears `debtWeth()`; the authority `release()`
then works at maturity and the vault unlock follows.
