# Single-contract deploy plan — EWBLienSettlementAdapter

Status: HOLD. Nothing is deployed, signed or broadcast. This supersedes the
four-contract stack and the 29-transaction payload for signing purposes.

**Deploy mode switched to Foundry**: a separate funded deployer wallet deploys
`EWBLienSettlementAdapter` through `.github/workflows/deploy-adapter.yml` /
`scripts/deploy-adapter-foundry.sh` (initcode from `forge inspect` bytecode plus
`cast abi-encode` constructor call, sent with `cast send --create`, then
`forge verify-contract` in the same run, constructor `provider_ = 0xc82A…46cf`).
Do not sign or broadcast nonce 715 from
Ballet (`deploy/adapter-single-deploy-unsigned-txs.json` is no longer needed);
the live address will therefore depend on the deployer's nonce and will not be
`0xcDB004aE…9c7f`. Secrets needed: `DEPLOYER_PRIVATE_KEY` (deployer wallet, not
Ballet) and an RPC secret. `ETHERSCAN_API_KEY` is optional: when set the source
is verified in the same run, otherwise the deployed address is recorded and the
Etherscan verify workflow (`adapter` input) can verify it later.
When no key secret is set (`DEPLOYER_PRIVATE_KEY`, `DEPLOYER_KEY`,
`ADMIN_PRIVATE_KEY`, `BALLET_PRIVATE_KEY`, `EWB_ADMIN_PRIVATE_KEY` or
`PRIVATE_KEY`), the workflow generates an ephemeral deployer key inside the
runner, publishes its address in `deploy/ephemeral-deployer-pending.json`,
waits up to 45 minutes for a small ETH transfer (about 0.004–0.008 ETH) to that
address, then deploys and deletes the pending file (`deploy/live-adapter.json`
names the deployer key source). The key is masked in the log and never
committed.

## Exactly one contract is deployed

- Contract: `EWBLienSettlementAdapter` — source `contracts/EWBLienSettlementAdapter.sol`
- Constructor arguments: one — `provider_` (address), the Aave account that
  supplies WETH collateral and delegates WETH borrowing. Default for this plan:
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (Ballet).
- Owner: set in the constructor to Ballet (`owner = BALLET`), immutable;
  `owner()` returns Ballet. No Ballet key is used or stored anywhere.
- Creation bytecode: `deploy/creation-bytecode/EWBLienSettlementAdapter.hex`,
  6,929 bytes, sha256 `006c2c7e831ea6e88423564ca97945e14fe6192b999eac680fa93c348b119ffb`;
  runtime template 6,626 bytes, sha256 `f9cc9203ae5b852a45757687e3c8b57f0e9bae30f7205fd3ccbe57e5ad6b9b0e`.
- Compiler settings for `forge verify-contract --verify`: solc 0.8.19,
  optimizer 200 runs, evmVersion paris, viaIR false, metadata bytecodeHash ipfs.
  Standard-Json input: `deploy/verification/EWBLienSettlementAdapter.standard.json`;
  ABI: `deploy/verification/abi/EWBLienSettlementAdapter.json`.
- Predicted address: CREATE from Ballet at nonce 716 (only deployment) →
  `0x70878369fd32a215a988b33e30e4200bb4e58ed3`. Nonce 715 was the 0.005 ETH
  transfer to the ephemeral deployer on 2026-12-31 15:30 UTC.
- Unsigned payload: `deploy/adapter-single-deploy-unsigned-txs.json`
  (CREATE, `bindDeed`, Ballet Aave setup, one `drawUSDC`, and repay/release
  templates); the CREATE alone is `deploy/adapter-create-raw-tx.json`, and its
  full initcode hex (to paste as transaction `data`) is
  `deploy/adapter-initcode.hex`.

## How the adapter handles the rest — no other contract

1. Ballet calls `bindDeed(deedId, expiry)` once — records the #761/#871 deed
   (630 ETH face, 730-day minimum, rights must be unminted).
2. Provider (Ballet in the default plan) supplies WETH collateral to Aave on
   its own behalf (`approve Pool`, `supply(WETH, amount, provider, 0)`,
   `setUserEMode(0)`) — 50 WETH gives HF 2.1 at the 20 WETH cap; 47.62 WETH is
   the HF 2.0 floor.
3. Provider calls `approveDelegation(adapter, amount)` on the WETH variable
   debt token `0xeA51…0fFE` — the only borrowing permission the adapter gets.
4. Ballet calls `drawUSDC(amountWad, minUsdcOut, deadline)`: the adapter
   borrows WETH on the provider's behalf via that delegation, swaps on the
   fixed Uniswap V3 0.05% pool (`0xE592…1564`, fee 500), and transfers the
   USDC to Ballet's wallet in one atomic transaction. HF ≥ 2.0 is checked
   before and after; both rights must be unminted; any failure reverts the
   borrow, swap and transfer.
5. Repay: send WETH to the adapter (equal to the debt), call `repayWETH`.
   `release()` works only after the deed expiry and with zero WETH debt.

## Limits to confirm before signing

- **Cap is a constant 20 WETH** (≈ 32,000 USDC at ~$1,630). The adapter cannot
  draw 510,000 USDC; that needs a new deployment or a second dollar leg. The
  payload draws the full 20 WETH once (min 30,000 USDC), or split 5–10 WETH
  tranches by calling `drawUSDC` several times up to 20 WETH total.
- Enforcement is local to the adapter: it records `deedId`/`expiry` and checks
  #761/#871 unminted at draw, but it does not lock a vault or an ERC-6551
  account, so another pledge is not blocked on chain.
- No default or seizure function; liquidation is Aave's on the WETH collateral
  at HF 1.0. The deed stays recorded until `release()` after expiry.
- The Uniswap minimum is caller-supplied; the plan uses a conservative
  30,000 USDC minimum for a 20 WETH draw.

## Signing and verification (Etherscan only)

1. Sign the CREATE in Ballet's cold wallet (chain 1, nonce 716, value 0,
   data = `deploy/adapter-initcode.hex`, i.e. creation bytecode + ABI-encoded
   `provider`) and broadcast the raw transaction on
   `https://etherscan.io/pushTx`. Predicted address:
   `0x70878369fd32a215a988b33e30e4200bb4e58ed3`.
2. Verify source on Etherscan with Foundry: `forge verify-contract --chain
   mainnet --watch --constructor-args $(cast abi-encode "constructor(address)"
   0xc82A59594560A3010F336ebe2e9CC4794DCD46cf) 0x70878369fd32a215a988b33e30e4200bb4e58ed3
   contracts/EWBLienSettlementAdapter.sol:EWBLienSettlementAdapter`
   (or paste `deploy/verification/EWBLienSettlementAdapter.standard.json`).
3. All subsequent calls are made on Etherscan Write Contract at the verified
   address; no dashboard, website or WalletConnect.

Nothing has been signed, deployed or broadcast. Confirm the single-contract
scope and the 20 WETH cap before signing tx 716.
