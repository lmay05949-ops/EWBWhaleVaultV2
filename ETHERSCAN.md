# Etherscan-ready: what is set, and what to run

Three things make a contract verifiable, and all three are in this repository
now: the source with its SPDX licence, the compiler settings in `foundry.toml`,
and a constructor with no arguments to encode.

## 1. What is set

| Setting | Value | Where |
| --- | --- | --- |
| licence | `MIT`, first line | each contract's `SPDX-License-Identifier` |
| compiler | **solc 0.8.19** | `foundry.toml` |
| optimizer | on, **200 runs** | `foundry.toml` |
| EVM version | **paris** — the newest solc 0.8.19 supports (Cancun came in 0.8.24) | `foundry.toml` |
| `via_ir` | off | `foundry.toml` |
| imports | none — no OpenZeppelin, no forge-std | `contracts/*.sol` |
| constructor arguments | **none** — every value is a constant | `EWBSignOnlyUSDC`, `EWBTokenBoundAccount` |

`EWBRingFence6551` does take constructor arguments — `(address
accountImplementation, address owner, bytes32 salt)` — so it needs them ABI-encoded
at verification; the other two need none.

## 2. Build first, and read the bytecode hash

```sh
forge build
forge inspect contracts/EWBSignOnlyUSDC.sol:EWBSignOnlyUSDC bytecode | wc -c
```

The build must succeed before anything is verified: an Etherscan submission is
checked against the deployed bytecode, so a build failure here is a failed
verification there.

## 3. Deploy and verify — the owner's key, not in this repository

```sh
export ETHERSCAN_API_KEY=…              # your key, in your shell only
export RPC_URL=…                        # an archive endpoint, for verification

forge create contracts/EWBSignOnlyUSDC.sol:EWBSignOnlyUSDC \
  --rpc-url "$RPC_URL" --ledger --verify

# the ring-fence, with its three constructor arguments
forge create contracts/EWBRingFence6551.sol:EWBRingFence6551 \
  --rpc-url "$RPC_URL" --ledger --verify \
  --constructor-args <accountImplementation> 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf 0x0000000000000000000000000000000000000000000000000000000000000000
```

Nothing here holds a key: `--ledger` signs on your device, and `ETHERSCAN_API_KEY`
is yours, set in your shell and never written to a file. Both commands are
transactions — a deployment is the only thing a new contract needs, and no
contract here is that.

## 4. What Etherscan will show, and what it will not

- **A verified source of your own deployment** — exact match, because the source
  and the settings are the same ones that compiled it. That is the ordinary case.
- **Not a source for the deployed `EWBWhaleVaultV2` `0x7B9f…9A08`.** That
  contract's metadata hash (`0x4d6e9ed0…87f7`) comes from its own original
  source, so a fresh contract's bytecode is different and cannot be matched to it;
  see `VERIFICATION.md`.
- **Nothing is redeployed or changed** for the already-deployed contracts: a
  verification is a reading of a source, not a transaction.

## 5. What is not verified here

`forge` is not available on this device, so no build or `forge inspect` was run,
and nothing was deployed or submitted. The settings are ready; the command is the
owner's.
