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
