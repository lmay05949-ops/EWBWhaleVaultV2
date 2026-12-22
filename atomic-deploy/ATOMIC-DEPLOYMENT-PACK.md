# Atomic ERC-6551 token — deployment package (Ethereum Mainnet)

Status: **RETAINED FOR COMPATIBILITY — OBSOLETE FOR THE COLLECTIVE ESCROW ROUTE; DO NOT SIGN THIS PAYLOAD FOR THAT ROUTE.**
Nothing here is signed, sent, approved, borrowed, lent or moved. Nothing is
deployed. This package is the **standalone** `AtomicErc6551Token` creation; the
authorized route is now the collective 652 ETH escrow lock (rights 9332, 9246,
8949; 730 days; fresh oracle gate; `EWBCollectiveAtomicToken` on the
`fix/rwa-escrow-lien-verification` branch). The signing interface now shows the
collective sequence and is disabled until verified deployment calldata exists.
The collective financial instrument valuation (the 652 ETH rights face and the
81% LTV figures in `INSTRUMENT-FINANCE-VALUES.md`) is separate from an Atomic
token's USDC-backed supply and is not added to it.

The package deploys the **existing** `contracts/AtomicErc6551Token.sol` as-is
(solc 0.8.19, evmVersion `paris`, optimizer 200 runs, metadata bytecodeHash
`ipfs` + CBOR appended). No other token, intermediary wallet or extra contract
is introduced.

## Files

| File | What it is |
| --- | --- |
| `atomic-deploy-package.json` | The complete machine-readable package (all fields, reads, simulation, fees, checks, placeholders) |
| `creation-bytecode.hex` | Complete creation bytecode, 4,165 bytes (`0x…`) |
| `constructor-args.hex` | ABI-encoded constructor arguments, 224 bytes (`0x…`) |
| `deploy-data.hex` | `creation-bytecode` + `constructor-args` without the `0x`, 4,389 bytes — the transaction `data` |
| `deployed-bytecode-reference.hex` | Compiler reference runtime code (2,572 bytes) before immutable values are patched in at deployment |
| `unsigned-tx-eip1559.hex` | Unsigned EIP-1559 transaction, 4,417 bytes (`0x02 || rlp([...])`) |
| `unsigned-tx-legacy.hex` | Legacy signing alternative, 4,412 bytes (EIP-155, chainId 1) |
| `AtomicErc6551Token.abi.json` | ABI from the same compile |

Hashes (decoded bytes, sha256): creation
`0xc79a5ddcf1e7c2dfee4871f3df4da9c24e7dfca95c2589ae1ea8fb76bb5e6f94`;
deploy data `0xd3f08cf651a898cee769b25a5ca075e6ec157a716e7aad5ba2cfe37f91bd9896`;
source `0xb1411981b038e0fbb7f6404ecd03d8ac7afaa64e8e566e9dcad0b4bd276afb71`.

## Fixed configuration

| Item | Value |
| --- | --- |
| Network | Ethereum Mainnet, chainId 1 |
| Contract | `AtomicErc6551Token` |
| Name | `EWB Atomic 6551` |
| Symbol | `EWBA6551` |
| Decimals | 18 |
| Owner and recipient | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Backing address | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Constructor | `constructor(string,string,address)` = `("EWB Atomic 6551","EWBA6551","0xc82A…46cf")` |
| Supply rule | `totalSupply = USDC.balanceOf(backingAddress) * 1e12` at the deploy block |

The constructor requires `msg.sender == OWNER`, so the transaction must be sent
from the Ballet wallet `0xc82A…46cf`; no other address can deploy it.

## Live reads at block 26,681,892 (2026-12-21T22:56:47Z) — snapshot

| Read | Value | Source |
| --- | --- | --- |
| USDC `balanceOf(0xc82A…46cf)` | **1,324,975** base units = **1.324975 USDC** | USDC `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` at block 26,681,892 |
| Expected supply | **1,324,975,000,000,000,000** base units = **1.324975 EWBA6551** | USDC read × 1e12 |
| Owner nonce | **693** (latest and pending) | owner wallet at block 26,681,892 |
| Owner ETH balance | 0.037538068908279146 ETH | owner wallet at block 26,681,892 |
| Chainlink ETH/USD | $1,486.5252 (answer `148,652,520,000`, 8 decimals) | feed `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419` |
| Predicted contract address | **`0xDa4c4c759BbbCF2eDf48B5f6388C5fa486847bE3`** | `keccak256(rlp([owner, 693]))[12:]`; code at it reads `0x` |
| Base fee | 82,078,466 wei | block 26,681,892 |

The predicted address was cross-checked with ethers `getCreateAddress` and the
manual RLP derivation. If the owner sends any transaction before deployment the
nonce changes and the predicted address changes with it: re-read the nonce and
re-derive before signing.

## Simulation (eth_simulateV1 at block 26,681,892)

The creation call and 8 read-only calls ran in one simulated block:

- Deployment status `0x1`, gas used **715,307**, one log:
  `Transfer(address(0), 0xc82a59594560a3010f336ebe2e9cc4794dcd46cf, 1324975000000000000)`
  emitted by `0xda4c4c759bbbcf2edf48b5f6388c5fa486847be3` (the predicted address).
- `totalSupply()` → `1324975000000000000`
- `balanceOf(0xc82A…46cf)` → `1324975000000000000`
- `name()` → `EWB Atomic 6551`; `symbol()` → `EWBA6551`; `decimals()` → `18`
- `backingUsdc()` → `1324975`; `fullyBacked()` → `true`
- `backingAddress()` → `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`

So the **entire initial supply (1.324975 EWBA6551) is minted directly to the
Ballet wallet** in the simulated deployment. `eth_estimateGas` on the creation
data succeeds (722,151); `eth_call` on the creation data returned 2,572 bytes of
runtime code (it differs from the compiler reference only in the immutable
value slots: `totalSupply` and `backingAddress`).

## Fees

| Field | Value |
| --- | --- |
| Base fee | 82,078,466 wei |
| Priority fee | **2 gwei** (explicit rule; node suggested 7 wei) |
| Max fee per gas | **2,164,156,932 wei** (2 × base fee + priority) |
| Gas estimate | 722,151 |
| Gas limit | **866,582** (`ceil(estimate × 1.20)`) |
| Max cost | 0.001875419442446424 ETH (≈ $2.7879 at the read ETH/USD) |
| Expected cost | 0.001503575046300366 ETH (≈ $2.2351 at the read ETH/USD) |

The owner's 0.037538068908279146 ETH covers the maximum cost. The base fee
changes every block: re-read it and the fee fields immediately before signing.

## Unsigned deployment transaction

| Field | Value |
| --- | --- |
| Type | EIP-1559 (`0x02`) |
| Chain ID | 1 |
| From | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| To | none (contract creation) |
| Nonce | **693** |
| Value | 0 |
| Gas limit | 866,582 |
| Max fee per gas | 2,164,156,932 wei |
| Max priority fee per gas | 2,000,000,000 wei |
| Data | `deploy-data.hex` (4,389 bytes) |
| Access list | empty |
| Unsigned serialized | `unsigned-tx-eip1559.hex` (4,417 bytes) |
| Signing hash | **`0xd500d1273014317f041cd7291704d105cd686612573d7e73c3a1d2ee9049b851`** |

The signing hash is `keccak256` of the EIP-1559 unsigned serialized bytes
(`0x02 || rlp([chainId, nonce, maxPriorityFeePerGas, maxFeePerGas, gasLimit,
to, value, data, accessList])`). If the wallet signs legacy transactions only,
use `unsigned-tx-legacy.hex` (same nonce, gasLimit and data, gasPrice =
2,164,156,932 wei, EIP-155 chainId 1); its signing hash is
`0x9f653c8a70d1042803d1befced2de5f786c15723db61b2c249207a3cc5ef511d`.

### Wallet-compatible signing step (Ballet)

1. Sign the EIP-1559 signing hash above with the Ballet key for
   `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (or import the unsigned
   serialized transaction into the wallet and sign it as an EIP-1559
   contract-creation transaction).
2. Signature fields: `r`, `s`, `yParity` (`0` or `1`; `v = 27 + yParity` if the
   wallet shows `v`).
3. Signed raw transaction:
   `0x02 || rlp([chainId, nonce, maxPriorityFeePerGas, maxFeePerGas, gasLimit,
   to, value, data, accessList, yParity, r, s])`.
4. Broadcast (`eth_sendRawTransaction`) only after explicit authorization.

Before signing, re-read: owner nonce (pending), `USDC.balanceOf(owner)`, base
fee / `eth_estimateGas`, and code at the predicted address (must still be
`0x`).

## Token import details (after deployment)

| Field | Value |
| --- | --- |
| Network | Ethereum Mainnet (chainId 1) |
| Wallet | Ballet wallet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Contract address | `0xDa4c4c759BbbCF2eDf48B5f6388C5fa486847bE3` (predicted for nonce 693; use the receipt's `contractAddress`, which must equal it if nonce 693 was the deployment nonce) |
| Name | EWB Atomic 6551 |
| Symbol | EWBA6551 |
| Decimals | 18 |
| Total supply | 1,324,975,000,000,000,000 base units = 1.324975 EWBA6551 |
| Wallet balance | 1,324,975,000,000,000,000 base units = 1.324975 EWBA6551 |
| Backing | USDC `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` at `0xc82A…46cf`, 1,324,975 base units (1.324975 USDC), read live |

In Ballet: **Coins** tab → add a custom ERC-20 token on Ethereum Mainnet with
the deployed contract address. Ballet lists it like the layer tokens; name,
symbol and decimals read from the contract.

There is **no redeem, burn or withdrawal function** in the contract: the token
is 1:1 backed by the USDC balance read (`backingUsdc()`, `fullyBacked()`), but
it is not a redeemable claim on USDC. Transfers revert while the USDC backing
does not cover the whole supply.

## After separately authorized deployment

Nothing below has been performed. Once deployment is authorized, broadcast,
and reported, the following are read back and recorded (fields are `null` in
`atomic-deploy-package.json` until then):

- transaction receipt: status, block number, `contractAddress` (must equal the
  predicted address if nonce 693 was used);
- `eth_getCode(contractAddress)` non-empty;
- `name()` = EWB Atomic 6551, `symbol()` = EWBA6551, `decimals()` = 18;
- `totalSupply()` = 1,324,975,000,000,000,000 (at the deploy block's 1,324,975
  USDC read);
- `balanceOf(0xc82A59594560A3010F336ebe2e9CC4794DCD46cf)` equal to
  `totalSupply()`;
- `backingUsdc()` = 1,324,975, `fullyBacked()` = true, `backingAddress()` =
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.

## Boundaries

- **HOLD** remains active for signing, broadcasting, lending, liquidation and
  NFT operations until explicitly authorized. No signature, transaction,
  approval, transfer or deployment exists.
- Aave is not part of this deployment.
- The collective instrument valuation is separate from this token's
  USDC-backed supply and is never added to it.
- The token is not represented as a redeemable claim on USDC.


## Ballet signing interface

A working static interface is at the repository root: preview
https://ewbwhalevaultv2-tp4t--preview.freemilk.app/ (source: `index.html`). It
uses WalletConnect v2 with the public relay project ID
`9e1152b9dc0318eea105dc31238fbc00` (override with `?reownProjectId=<32 hex>`
in the URL). It never asks for a private key, passphrase or recovery phrase: the
Ballet Crypto app opens WalletConnect, scans the QR or opens the pairing deep link
`balletcrypto://wc?uri=…`, and signs there.

Flow: connect (address and chain only) → refresh (latest block, pending nonce,
USDC.balanceOf(owner), predicted address, eth_estimateGas and eth_simulateV1 for
the deploy and the 8 token reads) → decoded contract creation → review →
refresh again immediately before the request → `eth_signTransaction` (or
`eth_sendTransaction` if the wallet session does not offer it).

If `eth_signTransaction` returns signed bytes, the page recovers the sender from
the signature with ethers, checks it is `0xc82A…46cf`, checks chainId 1, empty
`to`, value 0 and data equal, then broadcasts once via
`eth_sendRawTransaction` and waits for the receipt. If the wallet only offers
`eth_sendTransaction`, the wallet broadcasts; the page verifies `tx.from` on
chain and reads the receipt. It then reads code, name, symbol, decimals,
totalSupply, balanceOf(owner), backingUsdc, fullyBacked and backingAddress, and
shows the tx hash, receipt, contract address and the confirmed EWBA6551 balance.

Tested: the page loaded and validated the deploy data (sha256 matches), ran the
live refresh and simulation (USDC 1,324,975, nonce 693, predicted
0xDa4c…7bE3), drew the WalletConnect pairing QR and URI, and validated its
`Transaction.from` sender-recovery path with a test wallet signature. The Ballet
approval itself is still pending; nothing was signed or broadcast.
