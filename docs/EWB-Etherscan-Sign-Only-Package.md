# EWB Etherscan-Only Signing Package

Status: **HOLD_ACTIVE** — unsigned, not deployed, not broadcast. Signing mode: **Etherscan only**. Ballet (`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`) signs every transaction in the Etherscan UI with their own wallet (hardware wallet / WalletConnect). No private key, seed phrase or API key is stored in this repository or requested by the agent.

Machine-readable verification package: `deploy/verification/etherscan-package.json` plus one Standard-Json input per deployable contract in `deploy/verification/`. Builder: `scripts/build-verification-package.mjs` (run in `deed-hashes`).

## 1. Compiler settings (all four contracts)

- Solidity `0.8.19`, optimizer enabled, `200` runs, `evmVersion: "paris"`, `viaIR: false`, metadata `bytecodeHash: "ipfs"`.
- Etherscan Verify & Publish: choose **Solidity (Standard-Json-Input)**, compiler `0.8.19`, paste the matching `deploy/verification/<Contract>.standard.json`.

| Contract | Constructor arguments | Predicted address |
| --- | --- | --- |
| `EWBUnmintedDeedAccount` | none | `0xcDB004aE6B70CD45bbb646750502EF659aA79c7f` (nonce 715) |
| `EWBUnmintedRightsVault` | `oracle = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` | `0x70878369fD32a215a988B33e30e4200bb4E58eD3` (nonce 716) |
| `EWBMintingRightsAuthority` | `implementation = 0xcDB004aE…c7f`, `vault = 0x70878369…8eD3` | `0xA4a8080A7836902e4E97536137039d2a945ffd85` (nonce 717) |
| `EWBAaveDrawdownBridge` | `provider = 0xc82A…46cf` (default), `implementation = 0xcDB004aE…c7f`, `authority = 0xA4a8080A…fd85` | `0x0cce6d43fef7b3b6b686a09f4e497852c617fbce` (nonce 730) |

## 2. Signing rules (Etherscan only)

1. Use only `https://etherscan.io`, network Ethereum Mainnet (chain ID 1). Nothing is sent from scripts or CLI.
2. CREATE steps (steps 1–3 and step 16): Etherscan **Deploy Contract** (or a fresh contract deployment page), paste the exact creation bytecode from `deploy/creation-bytecode/<Contract>.hex` (single line, `0x`-prefixed) and the ABI-encoded constructor arguments from the payload `data` field. Constructor arguments are already appended in the payload `data` for steps 1–3 and 16.
3. CALL steps: verify the target's source first (section 1), then Etherscan **Write Contract**, connect the Ballet wallet, paste the exact arguments. Function name and arguments are in the payload `call`/`args`/`data` fields.
4. Nonces are sequential because each signed transaction increments Ballet's nonce: do not send unrelated transactions from Ballet during a sequence. The deed-only + WETH bridge sequence is 28 transactions using nonces 715–742 in the order of `deploy/weth-facility-unsigned-txs.json`. The USDC 100k payload (`deploy/usdc-100k-unsigned-txs.json`) is a separate four-call sequence at the pending nonce when signed.
5. Before each signing prompt, check: network Ethereum Mainnet, target address, function name, argument values, value = 0, nonce, and beneficiary `0xc82A…46cf` where a recipient is encoded.

## 3. The sign-only sets

1. **Deed-only activation (15 transactions):** `deploy/deed-only-unsigned-txs.json` — contracts and approvals only, no borrowing.
2. **WETH facility leverage loop (28 transactions, nonces 715–742):** `deploy/weth-facility-unsigned-txs.json` — extends set 1 with `EWBAaveDrawdownBridge`, recorder, bounded WETH supply/delegation and four gated draw/resupply tranches.
3. **100,000 USDC direct Aave draw, minimum functioning (4 transactions):** `deploy/minimal-etherscan-unsigned-txs.json` — no custom contract; bounded WETH approve, supply 160 WETH, `setUserEMode(0)`, `borrow(USDC, 100000000000, 2, 0, Ballet)`. Separate from sets 1–2; the 500,000 USDC template stays quarantined.
4. **Wrapper sign-off — delegator/delegatee WETH to USDC (29 transactions, nonces 715–743):** `deploy/usdc-deed-unsigned-txs.json` — the `EWBAaveDrawdownBridge` wrapper with the deed stack, caps 315 WETH, 800 WETH collateral and staged `drawUSDC` 10,000 / 100,000 / 400,000 USDC minimums settled to Ballet. Sign-off sheet: `docs/EWB-Wrapper-Sign-Off.md`. Only one of sets 2 and 4 is used: both start from nonce 715 and create their contract at nonce 730.

Sets 1, 2 and 4 are indexed in `deploy/verification/etherscan-package.json` (`signOnlySets`) and signed only from the Etherscan UI.

## 4. Payload details

- **Minimum functioning (Etherscan only, no custom contract):** `deploy/minimal-etherscan-unsigned-txs.json` — direct Aave V3 Pool calls only: bounded `WETH.approve(Pool, collateral)`, `Pool.supply(WETH, collateral, Ballet, 0)`, `Pool.setUserEMode(0)`, `Pool.borrow(USDC, 100000000000, 2, 0, Ballet)` (`0xa415bcad`, 100,000 USDC; collateral 160 WETH, projected HF 2.21 at the reference price, minimum 144.58 WETH). Override `BORROW_USDC_UNITS`/`COLLATERAL_WETH` in the builder for another size; the approve/supply WETH amount must not exceed the signing wallet's actual WETH balance. Sign the four calls from Etherscan only; no CREATE steps.

- **Deed-only (15 steps):** `deploy/deed-only-unsigned-txs.json`; step 12 (`lockDeedRights`) expiry is built at signing with `python3 scripts/build-lock-deed-calldata.py <expiresAt>` (`expiresAt >= signing timestamp + 730 days + margin`).
- **WETH facility (28 steps, nonces 715–742):** `deploy/weth-facility-unsigned-txs.json` — deed steps, bridge deployment, `setRecorder`, bounded `WETH.approve(Pool, 55 WETH)`, `Pool.supply(WETH, 35 WETH, Ballet, 0)`, `WETH_DEBT.approveDelegation(bridge, 20 WETH)`, then four `bridge.drawWETH(5 WETH)` + `Pool.supply(WETH, 5 WETH, Ballet, 0)` leverage tranches (in-contract HF >= 2.0 before and after each draw; projected 5.88 / 3.36 / 2.52 / 2.10, final 2.31 at 84% LT), plus the repay loop.
- **USDC 100,000 (separate, Pool-only, no fixed nonce):** `deploy/usdc-100k-unsigned-txs.json` — bounded `WETH.approve(Pool, 160 WETH)`, `Pool.supply(WETH, 160 WETH, Ballet, 0)`, `Pool.setUserEMode(0)`, `Pool.borrow(USDC, 100000000000, 2, 0, Ballet)` (`0xa415bcad`). Borrowed USDC lands in Ballet; dev payouts are separate `USDC.transfer` calls. The 500,000 USDC `0xa415bcad` borrow stays a quarantined, unsequenced template; do not merge or broadcast it with the 100k set.

## 5. Foundry-built Etherscan verification workflow

After Ballet deploys from the Etherscan UI, run `.github/workflows/etherscan-verify.yml` (Actions → Run workflow) with the deployed `implementation`, `vault`, `authority` and/or `bridge` addresses. It runs `forge build` and `forge verify-contract --chain mainnet --watch` with the ABI-encoded constructor arguments above, submitting source to Etherscan only (no transactions). It requires the owner-configured `ETHERSCAN_API_KEY` secret and fails closed if no address is given. Prefer this or the Standard-Json inputs in `deploy/verification/`; both use the same solc 0.8.19 / optimizer 200 / paris / viaIR false build.

## 6. Pre-sign gates

- Ballet pending nonce read immediately before signing; predicted addresses depend on nonce 715 (deed) and nonce 730 (bridge).
- `authorizedBorrowingWeth = 0` and `authorizedBorrowingUsdc = 0` until the owner explicitly authorizes the draw steps.
- Live checks: Ballet WETH balance (35 WETH for the WETH leverage payload; 160 WETH for the USDC 100k payload), USDC reserve active/not frozen/not paused with liquidity >= 100,000 USDC, health factor >= 2.0 after any draw, E-Mode 0.
- `fork-preflight` remains owner-blocked on `APPROVED_ACTIVATION_IMPLEMENTATION` until the implementation is deployed; set it only to the deployed address and re-run the activation workflow.
- Deed-only caveats stay as recorded: H-01 collection mint openness (#761/#871), M-03 oracle floor vs 315/630 ETH declared face, L-01 dynamic step-12 expiry.

## 7. After signing

Record every transaction hash, block and Etherscan link; verify runtime hashes against `deploy/deed-runtime-hashes.json` and `deploy/verification/etherscan-package.json`; keep financial HOLD until the owner explicitly activates financing.
