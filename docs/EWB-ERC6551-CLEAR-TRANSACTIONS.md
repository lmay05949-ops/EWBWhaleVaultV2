# ERC-6551 — the rest of the clear transactions

Read at Ethereum Mainnet block **26,752,383**. Nothing here is signed or sent.
Every transaction is from Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
(Ballet ETH 0.0143, WETH 0; nonce 716).

## Where the position stands

| Thing | Status |
| --- | --- |
| #761 account `0xdd09d41023aa5ef523fdec4f85c820f6a295cf30` | 173-byte proxy to the codeless implementation; 0 ETH, 0 WETH; `token()`/`owner()` return `0x` |
| #871 account `0x282f7d95843427b81290a0717c8ed0ff5b43f642` | same |
| Shared implementation `0x06515f6b597c272debd24f58f23f98a59d6e25dc` | 0 bytes of code |
| `ownerOf(761)` / `ownerOf(871)` | revert — both rights are unminted |

The two proxies cannot be repointed: a new implementation gives **new** account
addresses. The old proxies stay inert.

## Clear transactions, in order

### 1. Deploy the implementation (contract creation)

`EWBTokenBoundAccount`, no constructor arguments, data = `review-account/creation.hex`
from the `ewb-erc6551-account-review-only` artifact (or compile
`contracts/EWBTokenBoundAccount.sol` with 0.8.19, cancun, optimizer 200,
viaIR false). If this is Ballet's next transaction (nonce 716) the address is
predicted `0x70878369fD32a215a988B33e30e4200bb4E58eD3`; confirm from the receipt.
Record the address as `I` and verify the source on Etherscan/Sourcify.

### 2. Mint rights 761 and 871

`EWBTokenBoundAccount.owner()` reads `ownerOf(tokenId)`; while a right is
unminted `owner()` is `address(0)` and `execute` reverts `NotOwner`. Mint both
through the EWB NFT `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` until
`ownerOf(761)` and `ownerOf(871)` return Ballet. This is the step that turns the
account from a proxy into something with an authority.

### 3. Create the accounts under `I` (registry calls, Ballet)

Registry `0x000000006551c19487814612e58FE06813775758`,
`createAccount(address implementation, bytes32 salt, uint256 chainId, address
tokenContract, uint256 tokenId)`, selector `0x8a54c52f`, salt `0x00…00`, chain 1,
NFT `0x0c06…e3A4`:

- #761 calldata: `0x8a54c52f` + `I` + salt 0 + chain 1 + `0x0c06…e3A4` + `000…02f9`
- #871 calldata: same with the last word `000…0367`

Predicted for `I = 0x7087…8eD3` (registry `account()` view): #761
`0x6642419c3bD5857CAAf7aBC2e5ccFFb5f1bEA138`, #871
`0x44fAf0ED68a57165b786FDD5c78aB5e0Ec1C335c`. Record them as `A761`, `A871`.

### 4. Fund the accounts with real ETH/WETH

Ballet holds 0.0143 ETH and 0 WETH, so fund first, then send:

1. `WETH.deposit()` with value (wrap the ETH) — on `0xC02a…6Cc2`.
2. `WETH.transfer(A761, amount)` and `WETH.transfer(A871, amount)`.
   (Or send ETH directly to `A761`/`A871`; the account accepts it.)

Any supply to DeltaVault or Aave needs this first: activating the accounts does
not turn the 630 ETH deed valuation into spendable ETH.

### 5. Route into Aave V3 (only if the accounts are to supply)

Each account acts through `execute(address to, uint256 value, bytes data, uint8
operation)` with `operation = 0` (CALL), called by Ballet because `owner()` is
Ballet:

1. `execute(WETH 0xC02a…6Cc2, 0, approve(Pool 0x8787…A4E2, amount), 0)`
2. `execute(Pool 0x8787…A4E2, 0, supply(WETH, amount, A761, 0), 0)`

Order matters if a lender lien is set: `setLien(controller, wethAmount)` blocks
WETH approvals through `execute` (`WethAllowanceLocked`), so approve to the Pool
**before** setting the lien, or leave the lien unset and let only the balance
floor apply.

For DeltaVault, the account is the supplier/caller to the vault's own entry
point; that entry point is not in this repository's ERC-6551 build and must be
read from the vault before sending anything.

### 6. Verify after each step

`eth_getCode(A761)` and `eth_getCode(A871)` are non-empty; `token()` returns
`(1, 0x0c06…e3A4, 761 | 871)`; `owner()` returns Ballet; `isValidSignature` and
`isValidSigner(Ballet, "")` answer the magic value; `eth_getBalance` /
`WETH.balanceOf` show the funded amount; after the Aave steps
`getUserAccountData(A761)` shows the supplied collateral.
