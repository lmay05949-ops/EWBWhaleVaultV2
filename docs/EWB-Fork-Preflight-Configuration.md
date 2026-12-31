# Fork-preflight and authenticated Mainnet fork configuration

Status: **blocked on missing repository variables and an authenticated archive
RPC secret.** CI on `be55cab`: `forge`, `foundry-unit`, `deed-hashes`,
`format`, `preflight`, `broadcast-context`, `quarantine` and
`verifier-regression` passed; `fork-preflight` failed at
`APPROVED_ACTIVATION_IMPLEMENTATION` (empty), and `Aggregate Gate Enforcement`
failed as a dependent.

## Required repository configuration (owner-only to set)

### Secrets (Settings → Secrets and variables → Actions → Secrets)

| Secret | Purpose |
| --- | --- |
| `MAINNET_FORK_RPC` | Authenticated HTTPS archive RPC at the pinned block (`resolve-rpc.sh` exports it as `MAINNET_FORK_RPC`; public PublicNode now refuses archive requests at block 26,727,996: "Archive requests require a personal token") |
| `MAINNET_RPC_URL` (or `ETH_RPC_URL`, `FORK_RPC_URL`, `ARCHIVE_RPC_URL`, `ALCHEMY_RPC_URL`, `RPC`, `MAINNET_FORK_RPC`, `ALCHEMY_MAINNET_RPC_URL`, or a raw `ALCHEMY_API_KEY`) | Fallback authenticated RPC; also used by `erc6551-lien-setup-build.yml`, `funded-delegator-mainnet-fork.yml` and `origination-routes-fork.yml` (every `push` workflow accepts the same secret names as `scripts/resolve-rpc.sh`) |
| `ALCHEMY_API_KEY` (or `ALCHEMY_KEY`, `ALCHEMY_MAINNET_API_KEY`) or `ALCHEMY_MAINNET_RPC_URL` | Optional resolved archive provider |

### Variables (Settings → Secrets and variables → Actions → Variables)

| Variable | Required for | Current value |
| --- | --- | --- |
| `APPROVED_ACTIVATION_IMPLEMENTATION` | Certified runtime SHA-256 check of the deployed ERC-6551 implementation | **Unset** — and no candidate currently has code (see below) |
| `LIVE_LENDER_CONTROLLER` | `ActivationGateForkTest.testLenderControllerAuthority` | **Unset** |
| `LIVE_LENDER_CONTROLLER_CODEHASH` | Must equal `keccak256(code)` at the pinned block and latest | **Unset** |
| `LIVE_DELEGATOR` | Funded delegator (must not be Ballet) | **Unset** |
| `LIVE_DELEGATEE` | ABI-matching drawdown delegatee | **Unset** — recorded candidate `0x2E4C…2738D` fails the ABI check |
| `LIVE_DELEGATEE_CODEHASH` | `keccak256(code)` at pinned block and latest | **Unset** |
| `LIVE_DELEGATEE_RUNTIME_SHA256` | SHA-256 of the lowercase 0x code text | **Unset** |
| `APPROVED_ACTIVATION_SHA` | Set to the reviewed commit SHA for production certification (`ACTIVATION_CERTIFICATION_MODE=production`); development mode notes it unset | **Unset** |
| `ACTIVATION_CERTIFICATION_MODE` | `production` requires `APPROVED_ACTIVATION_SHA == HEAD_SHA` | **Unset** (defaults to development) |
| `FORK_BLOCK_NUMBER`, `FORK_BLOCK_HASH` | Optional overrides; workflow defaults are `26727996` and `0x2f5457d7d2fb81675b33f7af5f0dbc5a3928e217bbf0647210e0534bb825d32c` | Defaults apply |

Also `funded-delegator-mainnet-fork.yml` reads `LIVE_DELEGATOR` and
`LIVE_DELEGATEE`.

## Live evidence at block 26,744,254 (read-only)

* Ballet nonce latest = pending = **714** (`0x2ca`).
* Deed-only predicted addresses (nonce 714) all have **0 bytes** of code:
  implementation `0x699447D8…38df`, vault `0xcDB004aE…9c7f`, authority
  `0x70878369…8eD3`, accounts `0x9b33D0e2…009C`, `0x2dC2FBa9…6D41`.
* ERC-6551 candidate implementations all have **0 bytes** of code:
  `0x06515f6b…25dc` (existing proxy target), `0x21d225a0…D13F` (nonce 712),
  `0xCe3f74Ca…F0FC` (older recorded), `0x699447D8…38df` (nonce 714 predicted).
* Therefore `APPROVED_ACTIVATION_IMPLEMENTATION` cannot pass the runtime check
  yet: no deployed ERC-6551 implementation exists. Expected certified runtime
  SHA-256 is `fb7a7b30869efd1d498eac6ee17402930a5fd42d0dd017496fa4e609537909ce`.
* The recorded delegatee `0x2E4C…2738D` is `EWBMintingRightsVault`, whose ABI
  lacks the drawdown getters (`POOL`, `recipient`, `USDC_DEBT`, `borrowCap`,
  `totalOutstanding`, `outstanding`, `borrowFor`); see
  `EWB-ERC6551-DRAWDOWN-HARDENING.md`.

## Pinned-block archive note

`scripts/verify-activation-runtime.py` and `verify-delegatee-runtime.py` pin
block `26727996` with hash
`0x2f5457d7d2fb81675b33f7af5f0dbc5a3928e217bbf0647210e0534bb825d32c`. A public
unauthenticated endpoint refused archive reads at that block during this
review, confirming that `MAINNET_FORK_RPC` must be an archive-capable
authenticated endpoint.

Nothing here is signed, broadcast, deployed or financially activated.
