# EWBMasterWrapper — constructor parameters for mainnet deployment

Status: **NOT DEPLOYED.** No mainnet address exists; nothing signed or sent.

## Constructor (10 arguments, in order)

| # | Argument | Mainnet value |
| --- | --- | --- |
| 1 | `pool_` | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` (Aave V3 Pool) |
| 2 | `usdc_` | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` (Circle USDC) |
| 3 | `usdcDebt_` | `0x72E95b8931767C79bA4EeE721354d6E99a61D004` (USDC variable debt token) |
| 4 | `weth_` | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` (WETH) |
| 5 | `wethDebt_` | `0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE` (WETH variable debt token) |
| 6 | `oracle_` | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` (EWBGorillaOracle) |
| 7 | `whale_` | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` (WhaleVault V2, lock 2) |
| 8 | `nft_` | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` (EWB ERC-721) |
| 9 | `deedAccount_` | `0xF5e0704FA954BD2c99f85D42dD7a5c3d37856a0e` (ERC-6551 account #636 — **confirmed on chain**: ERC-6551 Registry `0x000000006551c19487814612e58FE06813775758` tx `0x81a28da8e2cd468c4df3fc65831462533b088db3afe4229f7ee7b0002a88090c` block 26,754,592; `token()` = (1, `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`, 636), `owner()` = `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, code = 348-byte proxy to `AccountV3Upgradable` `0x55266d75D1a14E4572138116aF39863Ed6596E7F`) |
| 10 | `creditor_` | **to be named** — the deed controller; only this address can call `acceptDeed`, `markDefault`, `liquidateDeed`. May be Ballet itself (self-administered deed); the Aave Pool cannot be used because it cannot send these calls |

## Artifacts (produced by `master-wrapper-build` workflow)

`master-wrapper/build/abi.json`, `creation.hex`, `runtime-template.hex`,
`standard-json-input.json`, `sha256.txt` — 0.8.19, optimizer 200, viaIR false,
evmVersion `paris` (solc 0.8.19 has no cancun target), ipfs metadata. Deploy the
artifacts' bytecode, not a cancun-targeted build, so the verified source matches
what is on chain.

## Deployment steps

1. Deploy `EWBMasterWrapper` from Ballet (or the creditor, but Ballet pays gas)
   with the ten arguments above; record the receipt address.
2. Creditor calls `acceptDeed(deedHash, rightsRoot)` — deed hash
   `0x36313309a16912a3c87783e3fa178114e30e3ced6e7e3913385e376f05fb3252`,
   rights root computed over the secured rights (`0x3fb54fe3`).
3. Ballet supplies real WETH/USDC **to its own Aave account** — the wrapper has no
   Aave position: `Pool.supply(WETH, amount, 0xc82A…46cf, 0)` (`0x617ba037`).
   Ballet holds 0 WETH today. Only then do `borrowUsdc` / `borrowWeth` pass the
   HF 2.0 and capacity checks.
4. Ballet approves delegation **to the deployed wrapper address**:
   `approveDelegation(<wrapper>, amount)` on the USDC variable debt token
   `0x72E95b8931767C79bA4EeE721354d6E99a61D004` (`0xc04a8a10`). The existing
   10,000 USDC delegation goes to the Route One wrapper `0x2E4C…2738`, not here.
5. Owner refreshes the oracle floor (`setManualFloor`, `0x3f38a36d`) on
   `0x5a82…1bEe`: the floor is stale and `ewbPool` answers no TWAP, so the value
   is capped at 50 ETH — any fresh value ≤ 50 ETH passes the wrapper's gate.
6. Ballet calls `borrowUsdc(amount)` (`0x631a20ba`); the wrapper borrows on
   Ballet's behalf and forwards the USDC.
7. Verify with Etherscan Standard-Json-Input (`standard-json-input.json`) and
   ABI-encoded constructor arguments.

Full audit, blockers and selectors: `EXECUTION-AUDIT.md` in this folder.
