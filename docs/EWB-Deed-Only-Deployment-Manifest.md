# Deed-only deployment manifest

Deed activation only — separate from the funded lending position. Declared deed
value 630 ETH; authorized borrowing **0 WETH**; Financial HOLD active. Nothing
here is signed, deployed or broadcast. Machine-readable copy:
`deploy/deed-only-deployment-manifest.json`.

## Terms

| Term | Value |
| --- | --- |
| Chain | Ethereum Mainnet (1) |
| Controller | Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Collection | Exposed Walls Banksy `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| Rights | `#761`, `#871` |
| Declared face | 315 ETH each, 630 ETH combined |
| Commitment | 730 days (63,072,000 s) |
| Facility cap | 20 WETH shared |
| Health floor | 2.0 |
| Settlement beneficiary | Ballet `0xc82A…46cf` (bridge configuration, not an authority field) |
| Deed ID | **not chosen** — a non-zero `bytes32` is required |

## Components

| Order | Contract / dependency | Constructor / role | Expected hashes |
| --- | --- | --- | --- |
| 1 | `EWBUnmintedDeedAccount` (`contracts/EWBUnmintedDeedAccount.sol`) | none | `deploy/deed-runtime-hashes.json` (recorded by CI for the certified commit) |
| 2 | `EWBMintingRightsAuthority` (`contracts/EWBMintingRightsAuthority.sol`) | `(implementation, vault)` | same file |
| 3 | `EWBTwoRightDeedBinding` (optional documentary prototype) | `(borrowerCodeHash, whaleCodeHash)` | same file |
| — | ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` | external |
| — | EWB NFT (collection) | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` | external |
| — | EWB floor oracle | `0x5A82A37899219f58cBd21D7F1873554eb5A21bEe` | external |
| — | WhaleVault | compatible vault with an unminted-right lock over 761+871 | **not established** (V1 `0x7048…07529` has `tiersLocked` true and `lockCount` 0 as last read) |
| — | `EWBCreditBridge` | separate milestone; Ballet settlement beneficiary configured there | not part of deed activation |

## Unsigned Ballet sequence (all from `0xc82A…46cf`, value 0)

1. Deploy `EWBUnmintedDeedAccount()` → implementation address.
2. Deploy `EWBMintingRightsAuthority(implementation, vault)`.
3. Registry `createAccount(implementation, 0x00…00, 1, 0x0c06…e3A4, 761)` and the
   same for `871` → two replacement bound accounts.
4. Authority `setImplementationApproval(implementation, true)`, then
   `setAuthority(761)` and `setAuthority(871)`.
5. Each account `configureDeedRole(authority, 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf)`
   (Ballet is the only accepted validation key).
6. Compatible WhaleVault: tier if required, then `lockMintingRights([761,871], purpose, expiresAt ≥ now + 730 days)` with 630 ETH face.
7. Authority `approveDeedByController(deedId, 761)` and `(deedId, 871)`.
8. Authority `bindLock(whaleLockId, deedId)`.
9. Read back `enforced(now)`, `lockState()`, `deedStatus(761/871)`, `controller()`, `owner()`.

The order is forced by the contracts: the implementation must have code before
`setImplementationApproval`; the authority must be approved before
`setAuthority`; both accounts must be bound on the authority before
`configureDeedRole`; the lock must exist before `bindLock`; and the deed must be
approved for both rights before `bindLock`.

## Open items before a signing payload

* Expected runtime/creation hashes for the certified commit (recorded by
  `.github/workflows/deed-runtime-hashes.yml` into `deploy/deed-runtime-hashes.json`).
* Independent review of the exact commit SHA (the formatter bot commit did not
  run push-triggered workflows, so the passing `forge` run belongs to the parent
  commit `0a44969`, not `84a74a9`).
* A chosen `deedId` (`bytes32`).
* A compatible WhaleVault lock over exactly 761 and 871.
* Credit bridge deployment and settlement beneficiary (separate milestone).
* Funded Aave position (separate milestone; authorized borrowing stays 0 WETH).

No calldata and no signing QR have been generated. Financial HOLD remains active.
