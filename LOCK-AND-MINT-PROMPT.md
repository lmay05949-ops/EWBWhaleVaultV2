# Developer prompt — lock the token and mint it to the wallet

Please lock the three fresh EWB minting rights in the V1 vault and mint the new
rights to my wallet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, subject to the
checks and rules below. This is the instruction for the next phase: verify, prepare
and then execute the locking and minting path. It is not a claim that anything has
been deployed, signed, sent or minted. No funds have moved.

## Scope

- Repository: **EWBWhaleVaultV1 only** — not EWBWhaleVaultV2, and not two vaults.
  The V1 repository link still has to be supplied and confirmed before any read,
  change or transaction. If the link is not supplied, stop and ask for it.
- One vault. Three fresh, unminted EWB rights. One receiving wallet:
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
- Do not reuse old token IDs or old locks. Read the three fresh token IDs from the
  collection's Mint logs or the owner's answer; record them before doing anything.

## Agreed WETH backing policy

WETH is recognised at its **1:1 ETH redemption peg** (`deposit()` wraps 1 ETH to
1 WETH; `withdraw()` burns 1 WETH for 1 ETH). WETH is not USDC and does not
establish any USDC balance.

| Right | Required WETH backing |
| --- | --- |
| Right 1 | **22 WETH** |
| Right 2 | **315 WETH** |
| Right 3 | **315 WETH** |
| Total | **652 WETH** |

Required checks and behaviour:

1. Each right's WETH must be held in that right's **deployed ERC-6551 account** or a
   verified **dedicated escrow** for that right; read `WETH.balanceOf(address)` at
   the pinned Mainnet block and print the address read, block, timestamp, source
   contract and raw value.
2. Never pool WETH across rights and never let the same WETH count as backing for two
   rights. Each right needs its own balance at or above 22 / 315 / 315 WETH.
3. **Reject minting** if the right's WETH-backed account or its implementation has
   not actually been deployed. When `eth_getCode` is empty, print `Not deployed` (or
   `Unavailable` for a failed read) and never show a zero as backing or collateral.
4. Keep **WETH backing**, **withdrawable ETH** and **USDC balances** separate in the
   records. WETH backing does not mean 652 ETH is withdrawable: WETH becomes ETH only
   through `WETH.withdraw` from the holder of that WETH. Do not claim any USDC from
   this backing and do not assume a 1:1 WETH/USDC relationship.
5. The vault face/cap must account for **652 WETH** across the three fresh rights.
   The existing 630 ETH two-lock cap cannot hold 22 + 315 + 315 = 652 without
   either raising the cap to 652 or recording the 22 WETH right outside that cap. Do
   not silently reuse or relabel an old 630 ETH lock.
6. Read each fresh token's tier on the verified V1 vault, and `tiersLocked`. If the
   verified vault's tiers are locked and the fresh IDs are unassigned, record that
   state before preparing any tier lock; do not use the unverified clone except with
   its unverified source clearly labelled.

## Lock and mint procedure

### 1. Read-only verification first

- Verify the V1 source repository, commit and compiler/build before changing anything.
- Read the three fresh token IDs and each `ownerOf`; read the vault, oracle floor
  and `tiersLocked`, and record every read with block, timestamp and contract.
- For each fresh right, read the ERC-6551 registry `account(...)` for its predicted
  or deployed account, then `eth_getCode`, `eth_getBalance` and `WETH.balanceOf`.
  Print `Not deployed` for empty code and `Unavailable` for failed reads.

### 2. Prepare the lock and mint payload (unsigned)

- Prepare exact decoded calldata for locking the minting rights on each of the three
  fresh token IDs, and for minting the new rights **to**
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, with the correct token IDs,
  tier/face values (22, 315 and 315 WETH), expiry and purpose.
- Show the owner, before any signature: chain ID 1, verified contract addresses, the
  three fresh token IDs, decoded calldata, gas estimate, expected face values and
  the transaction nonce. Do not sign or broadcast without the owner's separate
  approval.
- Require a passing read for every right's own WETH backing **before** its mint is
  allowed: 22 WETH for right 1, 315 WETH for right 2 and 315 WETH for right 3. If
  any read is `Not deployed` or `Unavailable`, that right is not minted until the
  backing account exists and reads the full amount.

### 3. Execute only after explicit approval, then record

- Obtain the owner's explicit approval for the exact signing package. The owner signs
  from the wallet; never ask for or store a private key or seed phrase.
- After the lock and mint transactions are confirmed, record for each right: the
  transaction hash, receipt, block, timestamp, the minted token's `ownerOf` (must be
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`) and the linked ERC-6551 account
  address with its code, `WETH.balanceOf` and `ownerOf` relationship.
- Verify with fresh on-chain reads after confirmation; do not report success until
  confirmed. Record every read's block, timestamp and source contract.

## Guardrails

- Do not deploy or change any contract from this phase without the owner's separate
  approval and verified V1 repository link.
- Nothing signed, approved, broadcast or minted yet; **no ETH or WETH has moved**.
- Never call the 22 / 315 / 315 WETH face “redeemable ETH” or a USDC balance.
- Keep Aave, USDC funding, credit lines and Circle arrangements out of this WETH
  backing scope.
- Every unavailable or undeployed read stays `Not deployed` or `Unavailable`, never
  zero, and no value is invented.
