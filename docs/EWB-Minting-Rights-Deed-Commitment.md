# EWB — Minting Rights Deed Commitment (Ballet review draft)

Human-readable deed for review, not executable transaction calldata.
Financial HOLD: ACTIVE. Nothing signed, sent or deployed.

## The deed as proposed

| Term | Value |
| --- | --- |
| Controller | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (Ballet) |
| Network | Ethereum Mainnet (chain 1) |
| Collection | Exposed Walls Banksy (`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`) |
| Minting rights | `#761` and `#871` |
| Declared face value | 315 ETH per right |
| Combined declared face value | 630 ETH |
| Proposed commitment period | 730 days |
| Governance | Ballet sole-controller authorization |
| Proposed facility limit | 20 WETH |
| Settlement beneficiary | Ballet |
| Authorization | On-chain controller approval |
| Conditions | Subject to verified rights, certified contract deployment, enforceable binding and lender acceptance |
| Effect | Does not authorize borrowing, asset transfers or credit delegation |
| Intended signing contract | `EWBMintingRightsAuthority.sol` |

## Cross-check against the amended contracts

Read from the amended source on `fix/erc6551-activation-gate`
(`contracts/EWBMintingRightsAuthority.sol`, `EWBUnmintedDeedAccount.sol`,
`EWBTwoRightDeedBinding.sol`), not from a deployment (none exists yet).

| Deed term | Contract source | State |
| --- | --- | --- |
| Controller is Ballet | `BALLET`, `owner`, `controller()` all `0xc82A…46cf` | matches |
| Mainnet only | `block.chainid == 1` guards on approval, bind and validation | matches |
| Collection | `NFT = 0x0c06…e3A4` (also the account footer's collection) | matches |
| Rights `#761`, `#871` | `RIGHT_761`, `RIGHT_871`; any other ID reverts `UnknownRight` | matches |
| 315 ETH per right / 630 ETH combined | `PROPOSED_VALUE_ETH = 315 ether`, `DEED_VALUE_ETH = 630 ether` | matches |
| 730-day term | `TERM = 730 days`; `bindLock` refuses a lock expiring sooner | matches |
| Ballet sole-controller authorization | `approveDeedByController` is `onlyOwner`; `balletControlsMintingRights()` reads the vault owner; the bound account accepts only Ballet as validation key | matches (amended) |
| Facility limit 20 WETH | `FACILITY_CAP_WETH = 20 ether`; `recordDraw` reverts `FacilityExceeded` above it | matches |
| On-chain controller approval | Ballet calls `approveDeedByController(deedId, tokenId)`; no off-chain signature needed | matches |
| Settlement beneficiary: Ballet | **Not a field of `EWBMintingRightsAuthority`** — the authority records `provider` and `recorder`; the beneficiary belongs to the bridge / drawdown configuration | **stated term, not enforced by the authority** |

## What is still missing before Ballet can sign

1. **Certified deployment address** of `EWBMintingRightsAuthority` — not
   deployed, so there is no contract address to sign against.
2. **Valid deed ID** — `deedId` is a non-zero `bytes32` passed to
   `approveDeedByController(deedId, tokenId)` and `bindLock(whaleLockId, deedHash)`;
   none has been chosen or recorded yet.
3. **A WhaleVault lock** of exactly `#761` and `#871` (630 ETH face, active,
   expiry ≥ now + 730 days) — `bindLock` reads it on-chain; as last read,
   V1 `lockCount` is 0.
4. **Bound accounts registered** for 761 and 871 on the authority
   (`setAuthority`) with the implementation approved (`setImplementationApproval`).
5. **Certification** of the amended source (Foundry + independent review) — the
   forge job passed on `0a44969`; formatting was committed by the bot as
   `84a74a9`; the fork-preflight gate still waits on the repository variables.

Because of (1) and (2), no executable calldata and no signing QR code have been
generated. Financial HOLD remains active.
