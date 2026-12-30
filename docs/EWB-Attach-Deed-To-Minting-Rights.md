# Attach the deed to minting rights #761 and #871

Status: **prepared; not executed**. The oracle floor must be reset to within
±5% of 315 ETH (299.25–330.75 ETH) first, then the Foundry workflow runs the
deed attachment from the administrator wallet `0xc82A…46cf` on Ethereum
Mainnet (chain 1). Nothing is signed by the agent.

## Step 1 — The oracle switch is built into the workflow

The live old oracle `0x5a82…1bEe` has `ewbPool()` set (`0x86cafd03…897f`) and
its TWAP read reverts, so `setManualFloor(315 ETH)` reverts with the 50 ETH
no-TWAP cap. Do not try to raise it there.

The attach workflow now deploys the fresh tiered oracle
`EWBFloorOracleFresh(Chainlink ETH/USD 0x5f4e…8419)` as its first transaction
and switches on the values: tier 0 (EPIC, the 315 ETH deed right) = **315 ETH**
and tier 1 (Super Rare) = **22 ETH**. The new deed vault is constructed with
this fresh oracle, and the authority reads the floor from that vault oracle —
so `oracleFloorEth` records **315 ETH**, backed by the ERC-6551 deed. The
old oracle and WhaleVault V1 `0x7048…` are left untouched.

## Step 2 — Run the Foundry workflow

Workflow: `.github/workflows/attach-deed-to-minting-rights.yml` (also triggers
on push of that workflow file, or run it from Actions → Run workflow).

Script: `script/AttachDeedToMintingRights.s.sol`. In one broadcast from
`0xc82A…46cf` it:

1. deploys `EWBFloorOracleFresh(Chainlink ETH/USD)` and calls
   `setTierFloor(0, 315 ether)` and `setTierFloor(1, 22 ether)`;
2. uses the account implementation already at `0x699447D8…38df` if it has
   code, otherwise deploys `EWBUnmintedDeedAccount` first;
3. deploys `EWBUnmintedRightsVault(oracle)` — the new compatible WhaleVault for
   the unminted rights; WhaleVault V1 `0x7048…` and frozen tiers stay
   untouched;
4. deploys `EWBMintingRightsAuthority(implementation, vault)`;
5. creates the two ERC-6551 accounts through the canonical registry for
   rights 761 and 871;
6. approves the implementation, registers both rights, configures the deed
   role on both accounts with Ballet as the validation key, wires the vault to
   the authority, locks rights #761/#871 for 731 days with the 630 ETH face
   (315 ETH per right), approves the deed
   `0x0f33fe08…24af` for both rights, and binds the lock to the deed;
7. checks `authority.enforced(now)` is true.

Required secret: `ADMIN_PRIVATE_KEY` (or `BALLET_PRIVATE_KEY`,
`EWB_ADMIN_PRIVATE_KEY`, `PRIVATE_KEY`) holding the key for `0xc82A…46cf`.
Optional secret: `MAINNET_RPC_URL` (falls back to `MAINNET_FORK_RPC`,
`ALCHEMY_MAINNET_RPC_URL`, or the public PublicNode endpoint).

The workflow then verifies every cross-link on chain (vault ↔ authority ↔
accounts ↔ oracle), the oracle values (tier 0 = 315 ETH, tier 1 = 22 ETH),
`enforced(now) = true`, `locked = true`, `deedHash`, `whaleLockId = 1`,
`oracleFloorEth = 315 ETH`, and the deployed runtime SHA-256 of the
implementation and the vault/authority against `deploy/deed-runtime-hashes.json`.

## Notes

* Predicted CREATE addresses from the deed-only manifest remain valid only if
  the administrator's nonce is still 714 with no implementation deployed, or
  715 with the implementation already deployed. The workflow reads the actual
  deployed addresses from the Foundry broadcast record and chain getters
  (`vault.oracle()`, `vault.deedAuthority()`, `authority.implementation()`,
  `authority.boundAccount(...)`) and verifies the code hashes, so a nonce
  shift does not silently mislabel anything.
* The old `EWBUnmintedDeedAccount` deployment workflow expects the
  implementation at `0x699447D8…38df` when run alone; if the attach workflow
  runs first and deploys everything, the standalone implementation workflow
  will report `AlreadyDeployed`.
* The bridge is not deployed by this workflow; when it is deployed from the
  admin wallet it must be pointed at this same deed vault, this fresh oracle
  and this authority (`setVault`, `setOracle`, `setDeedAuthority`).
* Financial HOLD remains active; this only attaches the deed to the minting
  rights. The bridge deployment and 10,000 USDC funding round remain separate.
