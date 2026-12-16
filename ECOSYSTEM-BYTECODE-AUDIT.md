# Ecosystem bytecode audit — every repository, read-only

Prepared 2026-12-15. Static source review and the already-recorded reads across
`EWB-Lock-Adapter`, `EWBWhaleVaultV2` and `../wayne-rock`. No code was deployed
or called, no build or test was run here, and no bytecode was invented.

## 1. Is this a pre-2021 grant or bail-out scheme, and is it battle tested?

No, on the record in this repository:

- **The campaign started November 2021, and every receipt is dated 2022.** The
  ERC-721 was created at block `14110092`, 2022-01-30, and the six `withdraw()`
  calls ran 2022-01-31 to 2022-04-11. No 2021 receipt exists
  (`EWB-Lock-Adapter/docs/EWB-Campaign-Claim-Audit.md`, `EWB-Audit-Pack.md` §4).
- **No 2021 valuation exists.** The "£800,000 2021 valuation" has no chain record
  (`EWB-Accountant-Pack.md:132`), and "$1,513.10 frozen at a 2021 rate" is a
  2026-12-09 reference (`EWB-Campaign-Claim-Audit.md:15`).
- **No bail-out scheme is recorded.** No document, contract or read in the three
  repositories names a bail-out, a rescue fund or a pre-2021 grant.
- **The one grant in the record is current.** The EIP-712 "EWB Royalty Grant"
  type and its payload builder (`docs/EWB-Royalty-Grant.md`, `docs/EWB-Signing-
  Manifest.md`) are a 2026 payload builder: it signs nothing, holds no key, and
  nothing in it is granted until both parties sign and Mainnet confirms.
- **Nothing here is battle tested.** The audits are findings, not fixes; no
  contract in either repository has been deployed by this repository, and no
  third-party audit, formal verification or fuzz run exists. One fork run is on
  record: `fork-check` job `151764617787`, 52 tests passed, 0 failed, at block
  `26629394` on `https://ethereum-rpc.publicnode.com` (2026-12-14). That is a
  test suite on a fork of the `EWB-Lock-Adapter` contracts, not the ERC-6551
  contracts and not a deployment; Actions is now refusing to start jobs on the
  account (billing), so nothing has run since `4226bdc`/`85eaec7`.

## 2. Where the bytecodes are, and where they are not

| Repository | Compiled bytecode held | Source files | ABIs | Deployed by this repository |
| --- | --- | --- | --- | --- |
| `EWB-Lock-Adapter` | **none**: no `out/`; `ringfence.lock` pins the keccak of each artifact it expects, and the creation bytecode is recorded as `null` (`docs/EWB-USDC-Deployment-And-Delegation-Status.json:63`) | 14 contracts, 17 test files | 8 files in `abi/` | nothing |
| `EWBWhaleVaultV2` | **none**: no `out/`; no compiler run recorded | 3 contracts, 2 interfaces | 1 verified ABI (`abi/EWBWhaleVault.json`) | nothing |
| `../wayne-rock` | **none** | none (a page and its ABI panels) | 4 ABIs, each as Sourcify returns it | nothing |

So "my bytecodes" in these repositories are: compiled bytecode **not held**, ABIs
**held**, and the deployed runtime bytecodes exist only on Mainnet and were read
through Sourcify, Etherscan and Blockscout, not fetched into a repository here.

## 3. The deployed bytecodes, as already recorded (Mainnet, chain 1)

| Address | What it is | Verified source | Note |
| --- | --- | --- | --- |
| `0x5A82A37899219f58cBd21D7F1873554eb5A21bEe` | `EWBGorillaOracle` | exact match, 2026-07-31, Sourcify 43136215 | floor oracle |
| `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` | `EWBWhaleVault` | exact match, 2026-09-20, Sourcify 51382923 | lock authority; R-1 to R-6 findings |
| `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D` | `EWBMintingRightsVault` | exact match, 2026-09-06, Sourcify 47187606 | the delegatee |
| `0xb4145e014A8338531f136FE73ECFed0dd452BA57` | `EWBCreditBridge` (WETH) | exact match, 2026-09-23, Sourcify 51561995 | `whaleVault()` `0x2E4C…`, not the whale vault |
| `0x173ee583c3263fBe41ac08B25484E9798102C12D` | `EWBDeltaNeutralVault` | exact match, 2026-09-19, matchId 51286011 | ABI and source external; no `approveDelegation` |
| `0xC810418CFB38E4b6cfE7Cc0ACb1bb4d0CF318c80` | `EWBRevenueRouter` | exact match, 2026-09-06 | not a USDC funding route |
| `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41` | callback target | **no verified source** (Sourcify 404) | has code: stETH, wstETH, Curve, Aave; the verified bridge `0xb414…` is absent from its code; not the bridge |
| `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` | `EWBWhaleVaultV2` | **unverified** | 2 locks, 630 ETH recorded face; not a proxy (no `impl()` selector) |
| `0x4e66693a6331788036E25b39d71e2aE82Be64d58` | V2's credit bridge | partial match | 0.03 ETH balance; delivers WETH |
| `0xCf193D6cE1925d47436E626b8B6B97486734534E` | older `EWBMintingRightsVault` label | **unverified** | not the verified minting vault |
| `0x23eC9DA9c912b434243E2f75dC6ed0bfBa0c7Bda` | older `EWBRevenueRouter` label | exact match, 2026-10-13 | not the revenue router above |
| `0x44839adEFd73eAB2c0929267D996762107f7E452` | credit gateway | **unverified**; ABI reconstructed from runtime bytecode | names are inferred; `borrowAllowance` and collateral gates read 0 |

The one address with no verified ABI and no source — `0x6EF4…9D41` — is the
pointer both `creditBridge()` and `deltaVault()` return on `0x7048…`; that is a
live contract's code, not a 404 on chain. Sourcify answers 404 for its source.

## 4. The sources that are prototypes, not deployed code

| Repository | Files | Status |
| --- | --- | --- |
| `EWB-Lock-Adapter`, contracts/ | `EWBChainOracle`, `EWBCreditBridgeWeth`, `EWBDrawdownBridge`, `EWBDrawdownVault`, `EWBLendPool`, `EWBLockAdapter`, `EWBPriceReader`, `EWBRightsCredit`, `EWBRoyaltySettlement` V1–V3, `EWBSystem`, `EWBTreasurySettlement`, `EWBWhaleVaultV2` | prototypes and fork code; no bytecode is compared with any deployed address |
| `EWBWhaleVaultV2`, contracts/ and src/ | `EWBRingFence6551`, `EWBTokenBoundAccount`, `EWBSignOnlyUSDC`, `EWBWhaleVaultV2Reconstructed`, `IEWBWhaleVaultV2Observed` | prototypes with open findings (`AUDIT-6551.md`); the reconstruction is labelled, not bytecode-matched |
| `../wayne-rock` | none | a read-only page against four verified ABIs |

The verified `EWBCreditGateway.reconstructed.json` is the one ABI reconstructed
from a deployed runtime bytecode; its names are inferred and its status is
unverified.

## 5. What the ecosystem audit finds, by severity

| Where | Finding | Status |
| --- | --- | --- |
| Minting rights and USDC credit (Part A) | four release-blocking tiers: A-1 to A-4 critical, A-5 to A-7 high, A-8 to A-10 medium, A-11 to A-12 low; each with a fix and acceptance criteria in `IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md` | open; release blocked |
| The separate ERC-6551 ETH ring-fence (Part B) | H-1 to H-4 blocking, M-1 to M-3 medium, L-1 to L-4 low (`AUDIT-6551.md`) | open; confined to the fence |
| The deployed `EWBWhaleVault` source | R-1 to R-6 (`EWB-Deployed-Vault-Source-Findings.md` in `EWB-Lock-Adapter`) | open |
| Ring-fence lock | `ringfence.lock` is not re-pinned and its site/scripts are stale; `netlify.toml` now protected | open; owner's re-pin |
| GitHub Actions | every job on `85eaec7` and `ee53d7b` failed before any step, GitHub billing message | nothing counts as passed |

## 6. What this audit does not claim

- It is not an audit by a third party, not a formal verification, and not a fuzz
  run. No contract has been tested by this repository except the one recorded
  `fork-check` run above.
- Nothing is battle tested, deployed, merged or released, and no URL serves any of
  this branch's ERC-6551 work.
- No figure here is new; each is a read already recorded in the documents it
  names.
