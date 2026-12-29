# ERC-6551 lien setup and 20,000 USDC drawdown build

Status: **HOLD.** The workflow `erc6551-lien-setup-build.yml` builds and reads
only. Nothing is signed, deployed, funded, transferred or broadcast. No
contract source is changed; the certified account source (`e4cb562`) is
checked unchanged on every run. The 500,000 USDC facility cap is retired; this
route is capped at a maximum aggregate outstanding principal of 20,000 USDC
(`20000000000`). The proposed delegatee `0x2E4C…2738D` is verified fail-closed
by `scripts/verify-delegatee-runtime.py` (see `docs/EWB-ERC6551-DRAWDOWN-HARDENING.md`).

## What the workflow reads and builds

Every contract state read is pinned to one block (`--block` on cast call and
code reads) and any RPC failure fails closed; an empty bytecode answer is
kept distinct from a failed read, and an unminted token is recognised only by
the collection's `nonexistent token` revert. Nonces are read once on
`pending` and allocated monotonically per emitted transaction; gas estimates
are taken on `pending` and buffered 1.35× (clamped to 180,000–1,500,000), and
EIP-1559 fee fields (`maxFeePerGas` / `maxPriorityFeePerGas`, no `gasPrice`)
are validated before any envelope is emitted. `FINANCIAL_STATUS=HOLD` and
`PUBLISH_BATCH=false` are asserted before the build.

Inputs (workflow_dispatch): `lien_controller` (required, no default),
`implementation` (deployed implementation address), `lien_weth` (default
315 ETH), `token_ids` (default `5919 761 871`), `delegator`, `delegatee`,
`settlement` (default the verified #5919 account), `min_health_factor`
(default 2e18).

Outputs (artifact `ewb-erc6551-lien-setup`):

1. `implementation-deployment-unsigned.json` — deployment of the certified
   implementation only, at the pending nonce, with its predicted address. It is
   separate from account creation.
2. `accounts-unsigned.json` — only when the supplied `implementation` has
   code at the pinned block whose runtime bytes equal the compiled certified
   runtime. It creates ERC-6551 accounts for #5919, #761 and #871 through the
   canonical registry. No NFT is transferred into its own account; the
   unminted rights #761 and #871 stay with the existing minting-rights
   architecture. Registry simulation is a pre-check only, not proof of a
   working account.
3. `lien-unsigned.json` — only when the implementation is verified and the
   #5919 account exists with a matching `token()` binding and owner
   `0xc82A…46cf`. It requires an explicit controller that is not the owner
   wallet, reads the existing lien and WETH spenders, funds the account with
   WETH if needed (a blocked step if the owner wallet holds too little), and
   builds `setLien(controller, lienWeth)`. Only the controller can
   `releaseLien` or claim the WETH up to the lien.
4. `drawdown-unsigned.json` — only when all financing conditions pass at the
   pinned block: implementation verified, #5919 account deployed and bound,
   lien set to the supplied controller with the required amount and WETH
   balance, delegatee deployed with `owner()` equal to Ballet `0xc82A…46cf`
   and `recipient()` equal to the #5919 settlement account, delegator Aave
   account data read (collateral, debt, available borrows, threshold, LTV,
   health factor), aWETH collateral held, `borrowAllowance(delegator,
   delegatee) >= 20,000 USDC`, Aave USDC price and reserve liquidity read,
   post-borrow health factor >= `min_health_factor`, Aave `borrow` simulation
   from the delegatee, and delegatee simulation (`borrowAndForward` or
   `borrowFor`). The unsigned transaction sends from Ballet to the delegatee;
   no Reown, WalletConnect, DEX, mock funding or automatic broadcast.
5. `artifacts/lien-queue-unsigned.json` — the combined unsigned EIP-1559 queue,
   checked by `scripts/check-artifact.mjs` for absent `gasPrice`, unique nonces
   and at least 1.25× headroom over each recorded estimate.

## Snapshot already read (block 26,727,389)

- Owner nonce 710; owner ETH 30,863,818,908,279,146 wei; WETH 0; USDC
  1,324,975 base units.
- Implementations: `0xed7f…a401` (CREATE address for nonce 709, spent on the
  registry call) has no code; account `0xf3ba…d601` from that call is inert.
  The next nonce 710 predicts `0x06515f…25dc`.
- With that predicted implementation, registry accounts are #5919
  `0xe4d6c11152a0c4dbf3590c1f40c1b5a340537196`, #761
  `0xdd09d41023aa5ef523fdec4f85c820f6a295cf30`, #871
  `0x282f7d95843427b81290a0717c8ed0ff5b43f642`.
- #5919, #4283 and #6037 are owned by `0xc82A…46cf`; #761 and #871 are
  unminted (`ownerOf` reverts nonexistent token; only the collection owner
  `0xCbe253E5363C13bff96974BDA6fA0cc25D949696` can mint).

## Still required

Deploy the implementation in its own signed transaction, re-run with
`implementation` set so its runtime bytecode is verified, create the accounts,
confirm an explicit non-owner lien controller, fund the #5919 account with
WETH and set the lien, then provide the funded delegator and deployed
delegatee for the drawdown payload. Nothing is claimed until the reads after
each transaction confirm it.
