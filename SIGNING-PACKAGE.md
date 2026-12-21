# Final signing package — Ethereum Mainnet (chainId 1)

Status: **package open, nothing signed.** No contract named here is deployed
on Mainnet yet, so every *target* address below is filled from its deployment
receipt at signing time; no address is invented and the fork-VM CREATE address
`0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` is never used as a mainnet
target. Selectors are printed by `cast sig` at signing time; the signatures are
listed so the selector can be checked byte for byte.

## 1. Fixed addresses (read, not invented)

| Role | Address | Source |
| --- | --- | --- |
| Chain | 1 | — |
| Owner / signer / beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` | constant in every contract |
| USDC (only redeemable asset) | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` | 6 decimals |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` | — |
| Collection | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` | owner-held IDs 9332, 9246, 8949 |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` | canonical |
| Chainlink ETH/USD feed | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419` | manifest |
| Verified vault (tiers locked today) | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` | lockCount 0 |
| Deployed single-floor oracle | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` | the vault's `oracle()` |

## 2. Targets to deploy (addresses filled at signing)

| Contract | What it is | Target |
| --- | --- | --- |
| `EWBTokenBoundAccount` | the ERC-6551 account implementation | deployment receipt — **not deployed** |
| `EWBFloorOracleFresh` | per-tier oracle, feed argument above | deployment receipt — **not deployed** |
| `EWBWhaleVaultFresh` | the fresh vault (oracle, implementation) | deployment receipt — **not deployed** |
| `AtomicErc6551Token` | atomic route token | deployment receipt — **not deployed** |
| `UsdcEscrowLeg` | leg B, the USDC escrow | deployment receipt — **not deployed** |
| `SelectiveLayerPull` | the slice layer | deployment receipt — **not deployed** |
| `CircleMintSettlementGate` | the settlement gate | deployment receipt — **not deployed** |
| `ForkUsdcGorilla` | the layer ERC-20, "Atomic Backed USDC" | deployment receipt — **not deployed** |

Fork-VM create addresses (for comparison only — never a mainnet target):
`AtomicErc6551Token` `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`,
`EWBWhaleVaultFresh` `0xF62849F9A0B5Bf2913b396098F7c7019b51A820a`,
`EWBTokenBoundAccount` `0x2e234DAe75C793f67A35089C9d99245E1C58470b`,
`UsdcEscrowLeg` `0x5991A2dF15A8F6A256D3Ec51E99254Cd3fb576A9`,
`SelectiveLayerPull` `0xFa12db4D7bB6b83e9B340FDE4a9A7281787a22D6`,
`CircleMintSettlementGate` `0x04A580608b55E0af16f4133Cc0cB5F012e3De305`.

## 3. Calls, signatures and gas (fork estimate + 20 %)

| Call | Signature (selector from `cast sig`) | Fork gas | Limit at +20 % |
| --- | --- | ---: | ---: |
| `setTokenTiers` | `setTokenTiers(uint256[],uint8[])` | 26,135 | 31,362 |
| `reserveRight` | `reserveRight(uint8,string,uint256)` | 223,687 | 268,424 |
| registry `createAccount` | `createAccount(address,bytes32,uint256,address,uint256)` | 72,721 | 87,265 |
| account `execute` (WETH deposit) | `execute(address,uint256,bytes,uint8)` | 81,082 | 97,298 |
| `bindRight` | `bindRight(uint256,uint256)` | 135,365 | 162,438 |
| `pull` | `pull(uint256,uint256)` | 159,129 | 190,955 |
| `recordAttestation` | `recordAttestation(address,uint256,uint256,bytes32)` | 44,242 | 53,090 |
| `revokeAttestation` | `revokeAttestation()` | 1,719 | 2,063 |
| `UsdcEscrowLeg.release` | `release(uint256)` | not measured alone | — |
| `ForkUsdcGorilla` deploy | constructor | not measured alone | — |

Decoded arguments that are fixed by the review:

- `setTokenTiers([9332, 9246], [0, 0])` — tier 0 (315 ETH) each.
- `reserveRight(0, "right-backed lock for USDC drawdown", 0)` — expiry 0.
- `createAccount(implementation, 0x0…0, 1, 0x0c06…e3A4, tokenId)`.
- `execute(WETH, 315000000000000000000, 0xd0e30db0, 0)` — WETH deposit in the account.
- `bindRight(lockId, tokenId)`.
- `pull(lockId, amountUnits)` — 1 unit = 1 USDC (6-decimal read).
- `new ForkUsdcGorilla("Atomic Backed USDC", symbol, escrow, layer, atomic, lockId)` — symbol is the owner's choice.
- `recordAttestation(0xc82A…46cf, amountUsdc, datedAt, referenceId)`.

## 4. Execution parameters (to set, then read fresh)

- **Priority fee:** explicit, not a default — proposed 2 gwei; max fee
  = 2 × the base fee read at signing + the priority fee. Never the 18 wei
  default.
- **Gas limit:** the limit column above (fork estimate + 20 %), set explicitly
  per call.
- **Nonce:** 685 as last read (block 26677711) — **must be re-read
  immediately** before the prompt; any owner transaction moves it and
  re-derives the predicted account implementation.
- **ETH balance at `0xc82A…46cf`:** last read 0.0380803 ETH at block
  26677711; a fresh read is required — the preview's read endpoint answered
  "No RPC endpoint is registered", so it was not read here. Still about
  0.062 ETH short of the 0.1 ETH mint price before gas.
- **Standalone exception:** the off-chain Circle Mint `personal_sign`
  address-proof message (§C of the checklist) sits outside this hold, once
  the Circle account ID is filled in.

## 5. Wallet and layer behaviour (verified in source)

- `ForkUsdcGorilla` is a plain ERC-20 with `name()`, `symbol()`,
  `decimals()` 18, `totalSupply()`, `balanceOf()`, `allowance()` — it appears
  as its own row beside the existing USDC row; the wallet label is **Atomic
  Backed USDC**.
- No `redeem`, `unwrap` or mint-on-demand: USDC `0xA0b8…eB48` stays the only
  redeemable asset; Circle issuance and settlement remain off-chain,
  escrow-gated, and nothing here mints USDC.
- Every transfer needs all three reads: USDC escrow covering the supply, the
  lock confirmed, and the atomic token backed.
- Outside the layer and its transfer gate: L1T / L2T / L3T, AAVE, CRO, PERP,
  `EWBCreditBridge`, and the Aave-side terms (E-Mode 0, the 855162000
  section-6c cap to `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`).
