# Deployment evidence status — wrapper route (NOT DEPLOYED)

Honest state: **nothing has been deployed to Mainnet yet.** No GitHub push is
reported here as a deployment. Read-only checks at Ethereum Mainnet block
26,750,450 (chain 1):

- Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` nonce latest = pending = 715.
- `eth_getCode` returns `0x` at every predicted address:
  `0xcDB004aE6B70CD45bbb646750502EF659aA79c7f`,
  `0x70878369fD32a215a988B33e30e4200bb4E58eD3`,
  `0xA4a8080A7836902e4E97536137039d2a945ffd85`,
  `0x0cce6d43fef7b3b6b686a09f4e497852c617fbce`.
- The deploy workflow job is skipped on every push because the repository
  variable `DEPLOY_ENABLED` is not `'true'`.

## What evidence exists

- Foundry compile and tests (GitHub Actions run
  https://github.com/lmay05949-ops/EWBWhaleVaultV2/actions/runs/52969628680,
  commit `5f1428b`, fork block 26,750,430): `forge` job **277 passed, 0 failed,
  3 skipped**, including `EWBAaveDrawdownBridgeUsdcForkTest` 4/4,
  `EWBLienSettlementAdapterForkTest` 4/4, `EWBRoundLoop` fork 1/1. This is a
  test log, not a deployment log: no deployment transaction has been broadcast,
  so no Foundry deployment log, no deployment transaction hash, no deployed
  address, no Etherscan verification result, no Etherscan Read/Write page and
  no `eth_getCode` runtime reading exist yet.
- Sources for the four contracts in `contracts/`:
  `EWBUnmintedDeedAccount.sol` (+ `EWBTokenBoundAccount.sol`),
  `EWBUnmintedRightsVault.sol`, `EWBMintingRightsAuthority.sol`,
  `EWBAaveDrawdownBridge.sol`.
- Creation bytecode: `deploy/creation-bytecode/<Contract>.hex` (verbatim, with
  sha256).
- Runtime template bytecode: `deploy/runtime-bytecode/<Contract>.hex`.
- Standard JSON ABIs: `deploy/verification/abi/<Contract>.json`.
- Selector tables: `deploy/verification/<Contract>.abi.json`.
- Standard-Json verification inputs: `deploy/verification/<Contract>.standard.json`.
- Constructor arguments (typed and ABI-encoded): `deploy/verification/etherscan-package.json`.
- Compiler: solc 0.8.19, optimizer 200 runs, evmVersion paris, viaIR false,
  metadata `bytecodeHash: ipfs`.
- Combined machine-readable package: `deploy/deployment-evidence.json` (status
  `NOT_DEPLOYED`; deployed address, deployment tx hash, Etherscan verification,
  Etherscan links and `eth_getCode` fields are null by design).

## Unsigned Foundry deployment payloads

`deploy/usdc-deed-unsigned-txs.json` (29 Ballet transactions, nonces 715–743):

| Step | Nonce | Payload | Predicted result |
| --- | --- | --- | --- |
| 1 | 715 | CREATE `EWBUnmintedDeedAccount()` | `0xcDB004aE6B70CD45bbb646750502EF659aA79c7f` |
| 2 | 716 | CREATE `EWBUnmintedRightsVault(oracle 0x5a82…1bEe)` | `0x70878369fD32a215a988B33e30e4200bb4E58eD3` |
| 3 | 717 | CREATE `EWBMintingRightsAuthority(impl, vault)` | `0xA4a8080A7836902e4E97536137039d2a945ffd85` |
| 4–15 | 718–729 | accounts, approvals, roles, vault lock, deed approvals, `bindLock` | — |
| 16 | 730 | CREATE `EWBAaveDrawdownBridge(provider, impl, authority)` | `0x0cce6d43fef7b3b6b686a09f4e497852c617fbce` |
| 17–19 | 731–733 | `setRecorder(bridge)`, `setFacilityCap(315 WETH)`, `setLifetimeCap(315 WETH)` | — |
| 20–23 | 734–737 | `WETH.approve(Pool, 800 WETH)`, `Pool.supply(WETH, 800 WETH, Ballet, 0)`, `Pool.setUserEMode(0)`, `WETH_DEBT.approveDelegation(bridge, 315 WETH)` | — |
| 24–29 | 738–743 | `setDrawLimit` + `drawUSDC` for 10,000 / 100,000 / 400,000 USDC minimums | USDC to Ballet |

Constructor arguments and Etherscan verification inputs are in
`deploy/verification/etherscan-package.json` and `docs/EWB-Wrapper-Sign-Off.md`.

## Signing instructions (external Ballet signing, no key in GitHub secrets)

1. Ballet signs steps 1–25 in `https://etherscan.io` (Mainnet, chain 1), one at
   a time in nonce order, using **Deploy Contract** for CREATE steps and
   **Write Contract** for calls. External wallet only; no private key is stored
   in this repository or in GitHub secrets.
2. After each CREATE confirms, read `contractAddress` from the receipt (it
   should equal the predicted address above when nonce 715 was used).
3. Run Actions → **Etherscan source verification (Foundry build)**
   (`etherscan-verify.yml`) with `implementation`, `vault`, `authority`,
   `bridge` and `provider`; it runs `forge build` and
   `forge verify-contract --chain mainnet --watch --constructor-args …`
   against Etherscan. Only `ETHERSCAN_API_KEY` is needed there — no Ballet key.
4. Fill `deploy/deployment-evidence.json` with the deployment tx hashes,
   deployed addresses, Etherscan verification results, Read/Write links and an
   `eth_getCode` byte length per address.

## Blockers

- `DEPLOY_ENABLED` is unset and the Foundry deploy workflow
  (`deploy-and-verify.yml`) also expects `DEPLOYER_PRIVATE_KEY` in secrets,
  which conflicts with "no Ballet private key stored in GitHub secrets";
  external Ballet signing of the payload above is the path that satisfies it.
- Ballet holds ~0.0194 ETH (block 26,750,450): check it covers all signed
  transactions at the signing gas price.
- Financing is not ready: no 800 WETH collateral is supplied (Ballet Aave
  account reads collateral 0, debt 0, HF max), so deployment and verification
  alone establish no borrowing capacity.
