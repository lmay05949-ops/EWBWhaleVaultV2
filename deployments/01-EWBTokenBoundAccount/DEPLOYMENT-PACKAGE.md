# Deployment sequence 1 — EWBTokenBoundAccount (Ethereum Mainnet)

Status: **UNSIGNED — AWAITING BALLET WALLET REVIEW AND SIGNATURE; NOT SIGNED, NOT BROADCAST, NOT DEPLOYED.**

This is the first unsigned transaction of the dependency-ordered EWB collective
minting-rights escrow route:

1. `EWBTokenBoundAccount` (this package)
2. `EWBFloorOracleFresh` — Chainlink ETH/USD feed
3. `EWBWhaleVaultFresh` — account implementation and fresh oracle
4. Collective rights lock — fresh vault
5. `EWBCollectiveLockGate` — fresh vault address
6. Escrow and `EWBCollectiveAtomicToken` — verified lock and reserve backing

The primary collateral is the **restricted NFT minting rights** (token IDs 9332,
9246, 8949; 652 ETH recorded face; 730-day term; fresh ETH/USD oracle feed
`0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`; owner/controller/beneficiary
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`), **not deposited ETH**. No borrowing
or liquidation is authorized. Nothing in this package has been signed, broadcast
or deployed.

## Files

| File | What it is |
| --- | --- |
| `deployment-package.json` | Machine-readable package: compiler, bytecode, live reads, simulation, fees, transaction, signing and checks |
| `creation-bytecode.hex` | Creation bytecode with `0x`, 5,064 bytes |
| `constructor-args.hex` | `0x` — constructor has no arguments (0 bytes) |
| `deploy-data.hex` | Creation bytecode without `0x`; with empty constructor arguments this is the transaction `data`, 5,064 bytes |
| `deployed-bytecode-reference.hex` | Compiled deployed runtime bytecode, 5,032 bytes |
| `unsigned-tx-eip1559.hex` | Unsigned EIP-1559 transaction, 5,092 bytes (`0x02 || rlp([...])`) |
| `unsigned-tx-legacy.hex` | Legacy signing alternative, 5,087 bytes (EIP-155, chainId 1) |
| `EWBTokenBoundAccount.abi.json` | ABI from the same compile |

Hashes of decoded bytes (sha256):

- creation: `0x5c2f7e6e82f4f02cea3da881a1eef85ee653b2fefd5f7ff13dbae767500f89a6`
- deploy data: `0x5c2f7e6e82f4f02cea3da881a1eef85ee653b2fefd5f7ff13dbae767500f89a6`
- deployed reference: `0x26de88a8d3ef6c569d20fcd663a70be2db9d9da7b7fd83ad6eaf0d97556226d9`
- source (`contracts/EWBTokenBoundAccount.sol` at `355fbb2`):
  `0xc8e0b13e668e32bb4db425b1ff599eb132037f28d9d15bbdcb83895d39644c08`

## Fixed configuration

| Item | Value |
| --- | --- |
| Network | Ethereum Mainnet, chainId 1 |
| Contract | `EWBTokenBoundAccount` |
| Source commit | `355fbb2` |
| Constructor | `constructor()` — no arguments |
| Compiler | solc 0.8.19+commit.7dd6d404, evmVersion `paris`, optimizer 200 runs, metadata bytecodeHash `ipfs` + CBOR |
| Deployment wallet | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Standards | ERC-165, ERC-6551 account (`IERC6551Account`), ERC-6551 executable (`IERC6551Executable`), ERC-1271 |

The implementation has no constructor-time dependencies. It is deployed first;
later contracts use its address.

## Live reads at block 26,683,382 (2026-12-22T03:55:23Z) — snapshot

| Read | Value |
| --- | --- |
| Owner ETH balance | 0.037538068908279146 ETH (`37538068908279146` wei) |
| Owner nonce (latest and pending) | **693** |
| Predicted contract address | **`0xDa4c4c759BbbCF2eDf48B5f6388C5fa486847bE3`** |
| Code at predicted address | `0x` (not deployed) |
| Base fee | `118370119` wei |

The predicted address is `keccak256(rlp([owner, 693]))[12:]`. If the owner sends
any transaction before deployment, the nonce changes and the predicted address
changes with it: re-read the nonce and rebuild before signing.

## Simulation (`eth_simulateV1` at block 26,683,391)

The creation call and reads on the predicted address ran in one simulated block:

- Deployment status `0x1`; gas used **1,140,085**; no logs; returned runtime
  bytecode 5,032 bytes, matching the compiled deployed reference.
- `state()` → `0`
- `signer()` → `0x0000000000000000000000000000000000000000`
- `lienETH()` → `0`
- `lienController()` → `0x0000000000000000000000000000000000000000`
- `supportsInterface(0x01ffc9a7)` → `true` (ERC-165)
- `supportsInterface(0x6faff5f1)` → `true` (IERC6551Account)
- `supportsInterface(0x51945447)` → `true` (IERC6551Executable)
- `owner()` → status `0x0` / reverted. This is expected for the bare
  implementation: `owner()` calls `token()`, which reads the ERC-6551 footer from
  the contract's own code. A directly deployed implementation has no
  registry-appended footer, so `tokenContract` is zero and `owner()` reverts.
  This is **not** a deployment failure; token-bound account instances receive the
  footer from the registry.

`eth_estimateGas` on the creation data succeeded at **1,150,301**. `eth_call` on
the creation data returned 5,032 bytes matching the compiled runtime code.

## Fees

| Field | Value |
| --- | --- |
| Base fee | `118370119` wei |
| Proposed priority fee | **2 gwei** (`2000000000` wei, explicit) |
| Max fee per gas | `2236740238` wei (`2 × base fee + priority`) |
| Gas estimate | `1150301` |
| Gas limit | **`1380362`** (`ceil(estimate × 1.20)`) |
| Max cost | `0.003087511228406156 ETH` (`gasLimit × maxFeePerGas`) |
| Expected cost | `0.002436763266255819 ETH` (`gasEstimate × (base fee + priority)`) |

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
| Gas limit | `1380362` |
| Max fee per gas | `2236740238` wei |
| Max priority fee per gas | `2000000000` wei |
| Data | `deploy-data.hex` (5,064 bytes) |
| Access list | empty |
| Unsigned serialized | `unsigned-tx-eip1559.hex` (5,092 bytes) |
| Signing hash | **`0x9e7003ca2fbe44eb4426ff3a79b7f873985592b821924ac0da6cc45085a62b78`** |

The signing hash is `keccak256` of the EIP-1559 unsigned serialized bytes
(`0x02 || rlp([chainId, nonce, maxPriorityFeePerGas, maxFeePerGas, gasLimit,
to, value, data, accessList])`). If the wallet signs legacy transactions only,
use `unsigned-tx-legacy.hex` (same nonce, gasLimit and data, gasPrice =
`2236740238` wei, EIP-155 chainId 1); its signing hash is
`0x1d9cc8c01024b4958d314af041c3d72c3e1478873cca6253e157dc91dc0a861e`.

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

Before signing, re-read: owner nonce (pending), base fee / `eth_estimateGas`,
and code at the predicted address (must still be `0x`). If nonce changes, rebuild
the transaction and the predicted address.

## After separately authorized deployment

Nothing below has been performed. Once deployment is authorized, broadcast and
reported, read back and record:

- transaction receipt: status, block number, `contractAddress` (must equal
  `0xDa4c4c759BbbCF2eDf48B5f6388C5fa486847bE3` if nonce 693 was used);
- `eth_getCode(contractAddress)` must match `deployed-bytecode-reference.hex`
  (5,032 bytes);
- `supportsInterface(0x01ffc9a7)`, `supportsInterface(0x6faff5f1)` and
  `supportsInterface(0x51945447)` all true;
- `state()`, `signer()`, `lienETH()`, `lienController()` initial values;
- `owner()`: expected to revert for the bare implementation because
  `tokenContract` is zero without an ERC-6551 footer; record the observed result.

Only then proceed to deployment sequence 2 (`EWBFloorOracleFresh`), with its own
unsigned transaction and authorization.

## Underlying minting contract — enforcement gap

The collection is `ExposedWallsBanksy` at
`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` (Sourcify exact_match, matchId
1922727, solc 0.8.4). Its collection owner is
`0xCbe253E5363C13bff96974BDA6fA0cc25D949696`, not the `0xc82A` admin.

Its `mint(bytes32[],uint256,uint256)`, `airdropList` and `airdropUser` do **not**
read `EWBWhaleVaultFresh`, a vault lock, or `isMintingRightLocked`.
`tokenPool` is private and not enumerable; token IDs are selected randomly, and
there is no function to mint a chosen token ID. While the collection is
unpaused, anyone can mint. Locking a right therefore does not reserve or prevent
the collection from minting that token ID.

**Conclusion:** the escrow restriction is **not enforceable by the collection
contract alone**. Without replacing the collection, the available operational
control is the collection owner's `setPaused(true)` plus owner-only airdrops while
paused, or a separately authorized lock-aware wrapper/minter. A liquidation flag
alone is not recovery; lender-facing release still requires verification that the
actual minting authority enforces the vault lock.

## Boundaries

- **HOLD** remains active for signing, broadcasting, lending, liquidation and NFT
  operations until explicitly authorized. No signature, transaction, approval,
  transfer or deployment exists.
- The primary collateral is the restricted minting rights, not deposited ETH.
- The collective financial instrument valuation is separate from any USDC-backed
  supply and is not added to it.
- Only deployment sequence 1 is prepared here; sequences 2–6 are listed for
  dependency order only.
