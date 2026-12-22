# Compiled deployment artifacts — current source

All artifacts below were compiled with solc **0.8.19+commit.7dd6d404**,
`evmVersion: "paris"`, optimizer 200 runs, metadata `bytecodeHash: "ipfs"` +
CBOR, from the current repository sources. Nothing here is signed, broadcast or
deployed.

| Sequence | Contract | Creation bytecode | Creation bytes | Creation sha256 (decoded) | ABI | Constructor |
| --- | --- | --- | ---: | --- | --- | --- |
| 1 | `EWBTokenBoundAccount` | `deployments/01-EWBTokenBoundAccount/creation-bytecode.hex` | 5,188 | `0xb3ad9de377cb29493d0ae77688404eee78544aba6cd5903f28d25f8ea6427bc7` | `deployments/01-EWBTokenBoundAccount/EWBTokenBoundAccount.abi.json` | `constructor()` — no arguments |
| 2 | `EWBFloorOracleFresh` | `deployments/02-EWBFloorOracleFresh/creation-bytecode.hex` | 4,194 | `0x864eee65709b364ace2fc6b6bae30d20777546de0cf3f6aa8178a1d47b3a69da` | `deployments/02-EWBFloorOracleFresh/EWBFloorOracleFresh.abi.json` | `constructor(address ethUsdFeed_)` |
| 3 | `EWBWhaleVaultFresh` | `deployments/03-EWBWhaleVaultFresh/creation-bytecode.hex` | 15,085 | `0xc27abfe6fb1239789f4f06137eec49149a51b957b22d7585fbd0e308824c545f` | `deployments/03-EWBWhaleVaultFresh/EWBWhaleVaultFresh.abi.json` | `constructor(address oracle_, address accountImplementation_)` |

Deployed runtime references (compiled, for verification):

- `EWBTokenBoundAccount`: 5,156 bytes, sha256
  `0xd9cb7296fbf96b82f528df79b21b4752835490fec0f2c44da3cd24d8e5fbd439`
  (source commit `0c21dbf`).
- `EWBFloorOracleFresh`: 3,743 bytes, sha256
  `0xc1cce945c19bc41f85e52ab6d5df24f2bb96e2e6f6f405860d0feb1ccfc75568`.
- `EWBWhaleVaultFresh`: 14,730 bytes, sha256
  `0x4956ba2b25f1c95520d2dcd4e042bb1c8626c2f768d13f5595f02d657aece6c9`
  (current source `fac9c75`; WETH deposit prerequisite removed in `690a3d1`).

## Constructors

- **EWBTokenBoundAccount**: no arguments; `constructor-args.hex` is `0x`.
- **EWBFloorOracleFresh**: constructor takes the Chainlink ETH/USD feed
  `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`. ABI-encoded argument:
  `0x0000000000000000000000005f4ec3df9cbd43714fe2740f5e3616155c5b8419`.
- **EWBWhaleVaultFresh**: constructor takes the deployed `EWBFloorOracleFresh`
  address and the deployed `EWBTokenBoundAccount` address. These must be the
  actual deployed addresses from sequences 1 and 2, not guessed addresses. The
  vault constructor requires both to have code and verifies the oracle feed.

## Status

- Sequence 1 (`EWBTokenBoundAccount`) has the complete unsigned deployment
  transaction package in `deployments/01-EWBTokenBoundAccount/`. It has not been
  signed or broadcast.
- Sequences 2 and 3 have compiled creation bytecode and ABI committed here.
  No deployment transaction is prepared for them yet; each waits on the actual
  deployed address of the previous sequence.
- The current `EWBWhaleVaultFresh` source no longer requires a WETH deposit to
  record rights face; the WETH constant remains for ABI compatibility. Recording
  rights is not proof of external minting enforcement.
