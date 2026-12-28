# ERC-6551 lien setup — unsigned build for EWB #5919 and the two unminted rights

Status: **HOLD.** The workflow `erc6551-lien-setup-build.yml` builds and reads;
it does not sign, deploy, fund, set a lien or move a token. Nothing in this
document is a claim that a transaction was sent. The certified account source
(`e4cb562`) is unchanged.

## What is live on chain (read at block 26,727,389)

| Read | Value |
| --- | --- |
| Owner / holder (`0xc82A…46cf`) nonce | 710 |
| Owner ETH | 30,863,818,908,279,146 wei (0.030863818908279146 ETH) |
| Owner WETH | 0 |
| Owner USDC | 1,324,975 base units (1.324975 USDC) |
| `ownerOf(5919)`, `ownerOf(4283)`, `ownerOf(6037)` | `0xc82A…46cf` |
| `ownerOf(761)`, `ownerOf(871)` | reverts `ERC721: owner query for nonexistent token` (unminted) |
| Implementation `0xed7f…a401` code | `0x` (no code) |

The confirmed registry transaction (`0x1b87e1d0d7a6fcc412d2117a0a067f45364fce0b68f11eecac48231364491f10`,
block 26,727,199, owner nonce 709) called
`createAccount(0xed7f…a401, 0, 1, 0x0c06…e3A4, 5919)` and created account
`0xf3baa4238626760c07f6f36139b1b60a0a24d601` (code present, 173 bytes).

Two problems with that transaction:

1. `0xed7f0308a6e687b09f9b508e0f79902bd0aea401` is the CREATE address for
   owner nonce **709**, and nonce 709 was spent on the registry call itself.
   The implementation has no code and can no longer be deployed at that
   address by the owner wallet, so account `0xf3ba…d601` cannot answer
   `token()`, `owner()` or `setLien` (all reads return `0x`).
2. The account is derived from the implementation address, so a working
   implementation gives a different account for #5919.

At the snapshot the next owner nonce 710 gives implementation
`0x06515f6b597c272debd24f58f23f98a59d6e25dc`. Deterministic accounts for that
implementation (salt 0, chain 1, NFT `0x0c06…e3A4`) read from the registry,
and the `createAccount` simulation for each returns the same address:

| tokenId | account |
| --- | --- |
| 5919 | `0xe4d6c11152a0c4dbf3590c1f40c1b5a340537196` |
| 761 | `0xdd09d41023aa5ef523fdec4f85c820f6a295cf30` |
| 871 | `0x282f7d95843427b81290a0717c8ed0ff5b43f642` |

`createAccount` does not require the token to be minted; moving a token into
its account does.

## What the build produces

Workflow: `.github/workflows/erc6551-lien-setup-build.yml` (workflow_dispatch
or push on the review branch). Artifact: `ewb-erc6551-lien-setup`, containing
the creation/runtime bytes, ABI, certified source hashes and
`lien-setup-unsigned.json`. Inputs (dispatch): `lien_controller` (default the
settlement wallet `0xc82A…46cf` — change it to the lender or vault that may
`releaseLien`/`claimLien`), `lien_weth` (default 315 ETH, the Epic face),
`token_ids` (default `5919 761 871`).

The payload plans each transaction from the live nonce with calldata, gas
estimate, expected account and the precondition that blocks it:

1. Deploy `EWBTokenBoundAccount` (certified source) at the live nonce; record
   the predicted implementation address.
2. `createAccount` through the canonical registry
   `0x000000006551c19487814612e58FE06813775758` for **5919, 761 and 871**
   (both unminted rights included).
3. `WETH.transfer(account5919, lien_weth)` to fund the #5919 account. Live
   reads show the owner wallet holds 0 WETH, so this step is marked blocked
   until the account is funded from a WETH source.
4. `account5919.setLien(controller, lien_weth)` from the holder
   `0xc82A…46cf`. Requires the implementation deployed, the account funded and
   no WETH spender allowance on the account.
5. `safeTransferFrom(owner, account761, 761)` and
   `safeTransferFrom(owner, account871, 871)` to move both unminted rights into
   their accounts. Both are marked blocked until the tokens are minted; only
   the collection owner `0xCbe253E5363C13bff96974BDA6fA0cc25D949696` can mint.

## Still required from the owner

- Sign the implementation deployment first; re-read `cast nonce` and the
  predicted address before signing, since the payload's nonces are a plan.
- Fund the #5919 account with at least the lien amount of WETH.
- Confirm the lien controller address before signing `setLien` (it is
  one-time; only the controller can release or claim the lien).
- Have the collection owner mint 761 and 871 to `0xc82A…46cf`, then move both
  into their accounts.
- Read back `token()`, `owner()`, `lienController()`, `lienWETH()` and the
  account WETH balance after each transaction; until then the lien is pending.

Financial HOLD; no transaction is signed or sent from this repository.
