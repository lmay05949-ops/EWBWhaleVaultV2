# ERC-6551 accounts #761 and #871 — verification

Read-only, block **26,727,774** (Ethereum Mainnet, chain 1). Nothing signed or sent.

## Result: accounts exist, but the implementation has no code

| Check | #761 | #871 |
| --- | --- | --- |
| Registry transaction | block 26,727,663, tx `0x6fe4d1aa…86795`, owner nonce 710 | block 26,727,737, tx `0xcfc3c089…0b364`, owner nonce 711 |
| Account address | `0xdd09d41023aa5ef523fdec4f85c820f6a295cf30` | `0x282f7d95843427b81290a0717c8ed0ff5b43f642` |
| Code | 173 bytes ERC-1167 proxy, footer `(chain 1, NFT 0x0c06…e3A4, tokenId)` | 173 bytes ERC-1167 proxy, same footer for 871 |
| Proxy implementation | `0x06515f6b597c272debd24f58f23f98a59d6e25dc` | same |
| Implementation code | **`0x` (0 bytes)** | **`0x` (0 bytes)** |
| `token()`, `owner()`, `state()`, `signer()`, `lienController()`, `lienWETH()`, `wethSpenderCount()` | all return `0x` (empty) | all return `0x` (empty) |
| `isValidSigner(0xc82A…46cf, "")` | `0x` | `0x` |
| ETH / WETH balance | 0 / 0 | 0 / 0 |
| `ownerOf(761)` / `ownerOf(871)` | reverts `ERC721: owner query for nonexistent token` (unminted) | same |

The accounts are not functional: every call delegatecalls to
`0x06515f…25dc`, which has no bytecode. The implementation was not deployed
before the two registry transactions.

## Why `0x06515f…25dc` can no longer be deployed by the owner

`0x06515f6b597c272debd24f58f23f98a59d6e25dc` is the CREATE address of the owner
wallet for **nonce 710**. Nonce 710 was spent on the #761 `createAccount`
transaction and nonce 711 on #871, so the owner's next nonce is **712** and its
predicted CREATE address is
**`0x21d225a0aadd360d41e79a1d527f5f3348e7d13f`**. The two existing accounts
keep pointing at the codeless `0x06515f…` address unless an implementation is
placed there by CREATE2; deploying at the current nonce gives a different
implementation and different account addresses.

Deterministic account addresses for implementation
`0x21d225a0aadd360d41e79a1d527f5f3348e7d13f` (salt 0, chain 1, NFT
`0x0c06…e3A4`, read at block 26,727,776):

- #5919: `0xf7cb755354d758d15860ead4965da7095bfc6ee9`
- #761: `0x9f1e1bb499bf95829ebcb6fbd96655391a87a08a`
- #871: `0x3b918f70c7a6067ab05ed9013d4531b71783f49c`

## To finish

1. Deploy `EWBTokenBoundAccount` (certified source `e4cb562`) from the owner
   wallet; read `cast nonce` first and verify the runtime bytecode against the
   compiled source.
2. Re-run the `ERC6551 lien setup build` with that implementation address; it
   verifies runtime bytecode before generating `createAccount` for #5919,
   #761 and #871.
3. Only after the implementation has code do `token()` and `owner()` answer;
   the existing accounts above stay inert and empty.

## Lending addresses (Ethereum Mainnet, chain 1)

| Role | Address |
| --- | --- |
| Aave V3 Pool | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| Pool Data Provider | `0x0a16f2FCC0D44FaE41cc54e079281D84A363bECD` |
| Aave Oracle | `0x54586bE62E3c3580375aE3723C145253060Ca0C2` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| USDC variable debt token | `0x72E95b8931767C79bA4eEe721354d6E99a61D004` |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |
| aEthWETH | `0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8` |
| EWB NFT | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` |
| WhaleVault V1 | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` |
| WhaleVault V2 | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` |
| EWB credit bridge | `0xb4145e014A8338531f136FE73ECFed0dd452BA57` |

The activation payload `deploy/erc6551-activation-unsigned.json` carries the
deployment, the three `createAccount` calls, the EPIC tier assignment, these
lending addresses and, when `lien_controller` is given on workflow_dispatch,
the WETH funding and `setLien` calls for the #5919 account. Unsigned only.
