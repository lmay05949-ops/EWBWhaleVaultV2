# Production deployment and Etherscan verification — wrapper route

Status: **HOLD_ACTIVE**, unsigned. Nothing in this repository signs, deploys or
broadcasts. Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` signs every
transaction in the Etherscan UI. Financial status and deployment readiness are
confirmed separately at the end.

The exact unsigned payload for every step is
`deploy/usdc-deed-unsigned-txs.json` (29 Ballet transactions, nonces 715–743,
provider Ballet by default; rebuild with `PROVIDER=0x…` for a separate
delegator). The sign-off sheet is `docs/EWB-Wrapper-Sign-Off.md`. Do not mix it
with the alternative sets in `docs/EWB-Etherscan-Sign-Only-Package.md` — only
one sequence starting at nonce 715 can be used.

## 1. Compile with forge build

CI (`forge` and `foundry-unit` jobs) runs `forge build` and `forge test` on
every push; both pass on this branch. Local equivalent on any machine with
Foundry:

```
forge build
```

Compiler: solc 0.8.19, optimizer 200 runs, `evmVersion` paris (compiled),
viaIR false, metadata `bytecodeHash: ipfs`. `foundry.toml` keeps
`evm_version = "cancun"` for fork execution only.

## 2. Unit and Mainnet fork tests

`forge test --no-match-path 'test/PR31ActivationForkGate.t.sol'` runs the unit
suites and the Mainnet fork suites (fork tests need `FORK_RPC_URL` /
`MAINNET_RPC_URL` and skip without an RPC). The wrapper route's tests:
`test/DeedOnlyRelease.t.sol`, `test/UnmintedDeed.t.sol`,
`test/UnmintedRightsVault.t.sol`, `test/FacilityCap.t.sol`,
`test/EWBAaveDrawdownBridgeUsdcFork.t.sol` (live fork `drawUSDC`),
`test/DeedStress.t.sol`. All pass on this branch.

## 3. Deployment scripts and constructor parameters

The production deployment uses the existing verified Mainnet infrastructure:
EWBGorillaOracle `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`, collection
`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`, ERC-6551 registry
`0x000000006551c19487814612e58FE06813775758`, Aave V3 Pool
`0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2`, USDC
`0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`, WETH variable debt token
`0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE`, Uniswap V3 SwapRouter
`0xE592427A0AEce92De3Edee1F18E0157C05861564` (pool fee 500).

| Order | Contract | Constructor parameters | Predicted address (nonce) |
| --- | --- | --- | --- |
| 1 | `EWBUnmintedDeedAccount` | none | `0xcDB004aE6B70CD45bbb646750502EF659aA79c7f` (715) |
| 2 | `EWBUnmintedRightsVault` | `oracle = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` | `0x70878369fD32a215a988B33e30e4200bb4E58eD3` (716) |
| 3 | `EWBMintingRightsAuthority` | `implementation = 0xcDB004aE…9c7f`, `vault = 0x70878369…8eD3` | `0xA4a8080A7836902e4E97536137039d2a945ffd85` (717) |
| 4 | `EWBAaveDrawdownBridge` (the wrapper) | `provider` (Ballet, or the delegator), `implementation`, `authority` | `0x0cce6d43fef7b3b6b686a09f4e497852c617fbce` (730) |

Creation data with ABI-encoded constructor arguments is in steps 1, 2, 3 and 16
of `deploy/usdc-deed-unsigned-txs.json` (`data` field), and the bytecode files
are `deploy/creation-bytecode/<Contract>.hex`.

Foundry deployment path: `scripts/deploy-wrapper-production.sh` runs with a
separate production deployment wallet (`DEPLOYER_PRIVATE_KEY`; it need not be
Ballet). That wallet deploys the four contracts with `forge create --broadcast
--verify` and creates the two ERC-6551 accounts, checks `owner()` is Ballet on
vault, authority and bridge, and writes `deploy/live-deployment.json`
(addresses, tx hashes, Etherscan links), `deploy/live-wiring-unsigned-txs.json`
and `deploy/live/broadcast.log`. The constructors assign ownership to Ballet
whatever the deployer, so the 13 owner-only wiring calls (approvals, roles,
vault lock, deed approvals, `bindLock`, `setRecorder`, caps) are left for
Ballet to sign in Etherscan from the generated wiring payload. It runs through
`.github/workflows/deploy-and-verify.yml`, which fires only when the repository
variable `DEPLOY_ENABLED == 'true'` or on manual dispatch, and needs the owner
secrets `DEPLOYER_PRIVATE_KEY`, `ETHERSCAN_API_KEY` and `MAINNET_RPC_URL` (or
`ALCHEMY_API_KEY`). Without those settings the workflow job is skipped and the
sign-only path below is used; the predicted addresses below assume Ballet is
the deployer at nonce 715, so a different deployer changes them and the script
records the actual addresses from the receipts.

## 4. Unsigned deployment transactions

`deploy/usdc-deed-unsigned-txs.json`, transactions 1–3 and 16. Steps 1–15
deploy and bind the deed (accounts, approvals, roles, vault lock, deed
approvals, `bindLock`); step 16 creates the wrapper. Step 12
(`lockDeedRights`) is fully encoded with expiry `1867017600` (2029-03-01;
override `EXPIRY` and rebuild if signing later).

## 5. Deploy following owner authorization

Ballet signs in `https://etherscan.io` → **Write Contract** / **Deploy
Contract** on Mainnet (chain 1), one transaction at a time in nonce order,
checking network, target, function, arguments and `value = 0`. Only stage 1
(steps 24–25) should be signed first; stages 2 and 3 after on-chain
verification.

## 6. Verify source, ABI and constructor arguments on Etherscan (Foundry)

After deployment, run `.github/workflows/etherscan-verify.yml` (Actions → Run
workflow) with the deployed addresses:

- `implementation`, `vault`, `authority`, `bridge`, `provider` (the wrapper's
  provider argument, Ballet unless a delegator was used).

It runs `forge build` and `forge verify-contract --chain mainnet --watch
--constructor-args <abi-encoded>` for each address, submitting source to
Etherscan only. It needs the owner-configured `ETHERSCAN_API_KEY` secret.
Alternative without the workflow: Etherscan Verify & Publish → **Solidity
(Standard-Json-Input)** with `deploy/verification/<Contract>.standard.json`
(the package also records the ABI-encoded constructor arguments in
`deploy/verification/etherscan-package.json`).

## 7. Confirm deployed runtime bytecode matches the approved build

Recorded template hashes are in `deploy/deed-runtime-hashes.json`:

- `EWBUnmintedDeedAccount` runtime 6,144 B `0d477c83…0544`
- `EWBUnmintedRightsVault` runtime 5,231 B `ec07a901…3fce` (immutables at
  `[601,32] [1852,32] [2693,32]`)
- `EWBMintingRightsAuthority` runtime 16,806 B `1b38a924…9ec7` (immutables at
  the ranges in the same file)
- `EWBAaveDrawdownBridge` runtime 12,399 B `61bbe282…f015` (creation 13,287 B
  `23b74c0d…7ee6`; the full record is in `deploy/verification/etherscan-package.json`)

Check each with `scripts/check-deployed-runtime.py <name> out/<file>/<Contract>.json
<eth_getCode hex> <expected-template-sha256>`, which masks the constructor
immutables and requires byte-for-byte equality with the compiled artifact.

## 8. Verify deed binding, minting rights, delegatee authority and Aave V3 integration

Read back after the transactions confirm:

- `vault.isMintingRightLocked(761)` and `(871)` true; `vault.tokenIdToLockId(761)
  == tokenIdToLockId(871) == 1`; `vault.getLock(1)` → `[761,871]`, 630 ETH,
  active, expiry 1867017600; `vault.tokenTiers(761) == (0, true)`.
- `authority.enforced(now)` true; `authority.deedHash()` equals the deed ID
  `0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af`;
  `authority.recorder() == bridge`; `authority.facilityCapWeth() == 315 WETH`;
  `authority.boundAccount(761)` / `(871)` are the two created accounts and
  `boundAccountApproved(deed, id)` true.
- `bridge.owner() == Ballet`, `bridge.provider() == provider`,
  `bridge.implementation() == 0xcDB004aE…9c7f`, `bridge.authority() ==
  0xA4a8080A…fd85`, `bridge.lifetimeCapWeth() == 315 WETH`.
- Aave V3: `WETH_DEBT.borrowAllowance(provider, bridge) >= 315 WETH` before the
  first draw; `Pool.getUserAccountData(provider)` collateral 800 WETH and
  health factor `>= 2.0`; after each `drawUSDC`, Ballet's USDC balance rose by
  at least the stage minimum, `authority.drawnWeth() == bridge.drawnWeth() ==`
  cumulative WETH drawn, and the provider's health factor is still `>= 2.0`.
- Fixed-route swap: the bridge approves only the Uniswap V3 SwapRouter
  `0xE592…1564` for the exact WETH amount and calls `exactInputSingle` on the
  500-fee WETH/USDC pool with `amountOutMinimum` equal to the stage minimum.

## 9. Direct Etherscan Write Contract links

Once deployed (addresses are deterministic at Ballet nonce 715–730 and match
the predicted table above):

- Wrapper: `https://etherscan.io/address/0x0cce6d43fef7b3b6b686a09f4e497852c617fbce#writeContract`
- Authority: `https://etherscan.io/address/0xA4a8080A7836902e4E97536137039d2a945ffd85#writeContract`
- Vault: `https://etherscan.io/address/0x70878369fD32a215a988B33e30e4200bb4E58eD3#writeContract`

If a transaction from Ballet precedes step 1, every predicted address moves;
read the created addresses from the receipts and use those on Etherscan.

## 10. Exact unsigned drawdown payload for Ballet signing

Steps 24–29 of `deploy/usdc-deed-unsigned-txs.json`:

| Step | Nonce | Call | USDC minimum | WETH drawn |
| --- | --- | --- | --- | --- |
| 24–25 | 738–739 | `setDrawLimit(6.18 WETH)`, `drawUSDC(6.18 WETH, 10000000000, 1814400000)` | 10,000 | 6.18 |
| 26–27 | 740–741 | `setDrawLimit(67.92 WETH)`, `drawUSDC(61.74 WETH, 100000000000, 1814400000)` | 100,000 | 61.74 |
| 28–29 | 742–743 | `setDrawLimit(314.86 WETH)`, `drawUSDC(246.94 WETH, 400000000000, 1814400000)` | 400,000 | 246.94 |

Projected health factor after all three: 2.134 (800 WETH collateral, 314.86
WETH debt, 84 % WETH liquidation threshold; the ratio is price-independent
because collateral and debt are both WETH). The deed cannot be released or
unlocked while the recorded debt stands (`outstandingByLock` gate).

## Deployment readiness vs financing readiness

- **Deployment ready:** sources compile and tests pass; bytecode and
  constructor arguments are exact; the wrapper's constructor checks pass on
  live state (implementation/authority derived, Aave/USDC/NFT constants);
  nothing is signed yet. Deployment needs only Ballet's signatures in Etherscan
  and Mainnet gas; Ballet held ~0.0194 ETH at block 26,749,940, so check that
  the balance covers all 29 transactions at the signing gas price.
- **Financing NOT ready:** Ballet holds 0 WETH and its Aave account reads
  collateral 0, debt 0, HF max at block 26,749,902; steps 20–21 require
  800 WETH. No funded delegator is confirmed. USDC reserve liquidity covers the
  stages (Aave aUSDC underlying ~665M USDC). Deployment and verification alone
  do not establish funded borrowing capacity; financial HOLD stays until the
  owner funds the collateral and authorizes a draw.
