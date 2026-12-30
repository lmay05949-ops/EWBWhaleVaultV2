# Attach the deed to minting rights #761 and #871

Status: **prepared; not executed**. The oracle floor must be reset to within
±5% of 315 ETH (299.25–330.75 ETH) first, then the Foundry workflow runs the
deed attachment from the administrator wallet `0xc82A…46cf` on Ethereum
Mainnet (chain 1). Nothing is signed by the agent.

## Step 1 — Reset the oracle value (owner `0xc82A…46cf`)

The live oracle `0x5a82…1bEe` currently has `useManualFloor = true`, floor
4.29 ETH, ETH/USD ~$1,564. `ewbPool()` is set (`0x86cafd03…897f`) and the TWAP
read reverts, so `setManualFloor(315 ETH)` currently reverts with the 50 ETH
cap. Reset the oracle (or the pool/TWAP state) so that
`getFloorPriceETH()` reads between 299.25 and 330.75 ETH, and confirm it is
fresh (`manualFloorMaxAge` 7 days).

The attach script checks this before broadcasting: outside that range it
fails closed with `OracleFloorOutOfRange`, sending nothing.

## Step 2 — Run the Foundry workflow

Workflow: `.github/workflows/attach-deed-to-minting-rights.yml` (also triggers
on push of that workflow file, or run it from Actions → Run workflow).

Script: `script/AttachDeedToMintingRights.s.sol`. In one broadcast from
`0xc82A…46cf` it:

1. uses the account implementation already at `0x699447D8…38df` if it has
   code, otherwise deploys `EWBUnmintedDeedAccount` first;
2. deploys `EWBUnmintedRightsVault(oracle 0x5a82…1bEe)`;
3. deploys `EWBMintingRightsAuthority(implementation, vault)`;
4. creates the two ERC-6551 accounts through the canonical registry for
   rights 761 and 871;
5. approves the implementation, registers both rights, configures the deed
   role on both accounts with Ballet as the validation key, wires the vault to
   the authority, locks rights #761/#871 for 731 days with the 630 ETH face
   (315 ETH per right), approves the deed
   `0x0f33fe08…24af` for both rights, and binds the lock to the deed;
6. checks `authority.enforced(now)` is true.

Required secret: `ADMIN_PRIVATE_KEY` (or `BALLET_PRIVATE_KEY`,
`EWB_ADMIN_PRIVATE_KEY`, `PRIVATE_KEY`) holding the key for `0xc82A…46cf`.
Optional secret: `MAINNET_RPC_URL` (falls back to `MAINNET_FORK_RPC`,
`ALCHEMY_MAINNET_RPC_URL`, or the public PublicNode endpoint).

The workflow then verifies the deployed runtime SHA-256 of the implementation
(`0d477c83…0544`), vault (`4d6856de…2eca`) and authority (`962955f5…7281`) and
reads `enforced(now) = true`, `locked = true`, `deedHash`, `whaleLockId = 1`
and `oracleFloorEth` back from chain.

## Notes

* Predicted CREATE addresses from the deed-only manifest remain valid only if
  the administrator's nonce is still 714 with no implementation deployed, or
  715 with the implementation already deployed. The workflow reads the actual
  deployed addresses from the Foundry broadcast record and chain getters
  (`vault.deedAuthority()`, `authority.implementation()`,
  `authority.boundAccount(...)`) and verifies the code hashes, so a nonce
  shift does not silently mislabel anything.
* The old `EWBUnmintedDeedAccount` deployment workflow expects the
  implementation at `0x699447D8…38df` when run alone; if the attach workflow
  runs first and deploys everything, the standalone implementation workflow
  will report `AlreadyDeployed`.
* Financial HOLD remains active; this only attaches the deed to the minting
  rights. The bridge deployment and 10,000 USDC funding round remain separate.
