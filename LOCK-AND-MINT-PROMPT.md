# Developer prompt — lock the token and send mint my tokens

Please get me to the point where the three fresh EWB minting rights are locked
in the vault and the mint is sent to my wallet
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, subject to the checks and rules
below. This is the instruction for the next phase: verify, prepare, and only then
lock and send the mint after my explicit approval. It is not a claim that anything
has been deployed, signed, sent or minted. No funds have moved.

## Current assessment (read-only; 2026-12-19)

| Item | Verified vault `0x7048…07529` | Clone `0x7B9f…9A08` |
| --- | --- | --- |
| Contract code | Present, 17,126 bytes (verified interface) | Source unverified |
| `lockCount()` | 0 | 2 |
| `totalLockedFaceETH()` | 0 | 630 ETH |
| `tiersLocked()` | **true** | false |
| Existing IDs | none reported | locks list **636, 640** (each 630 ETH; lock 1 inactive, lock 2 active) |
| `TOTAL_CREDIT_ETH()` | 6,391 ETH (semantic enforcement to verify) | 6,391 ETH |

This evidence informs the specification but does **not** establish that the three
fresh rights can be minted yet. Before preparing the final signing package:

1. Inspect the verified vault source and establish exactly what `tiersLocked()`
   prevents. Because the verified vault reports `tiersLocked() = true` and no locks,
   a **fresh verified deployment** may be required to assign tiers to the three new
   token IDs; do not assume `setTokenTiers` can still be called.
2. Confirm the intended fresh deployment and its owner.
3. Obtain the EWB rights collection's **mint ABI/source** and verify its mint
   authorisation. The vault ABI has no mint function and cannot establish minting;
   tokens **636 and 640 remain excluded** because the clone's two locks use them.
4. Verify the canonical WETH contract and the three separate account/escrow
   balances at one pinned block; verify the ERC-6551 implementation and account
   code before counting any backing, printing `Not deployed` where code is empty.
5. Confirm how `TOTAL_CREDIT_ETH()` is enforced and that the 652 ETH face-value
   allocation (22 + 315 + 315) is permitted. Do not treat it as available
   collateral until the source confirms the limit.
6. Resolve the original **EWBWhaleVaultV1 repository-access blocker** (no V1
   repository was reachable on GitHub; the supplied ABI and live reads do not
   replace the collection source or deployment evidence).

Every item above must be read with its block, timestamp and source contract; an
unavailable read stays `Unavailable`, never zero. Nothing is inferred.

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
5. The total credit cap read live at block `26672216` is **6,391 ETH**
   (`TOTAL_CREDIT_ETH = 6391000000000000000000`), so 22 + 315 + 315 = 652 WETH
   fits within it. The **630 ETH** is the face currently locked on the
   `0x7B9f…9A08` clone (two locks), not the cap. Do not reuse or relabel those
   old locks as the three fresh rights.
6. Read each fresh token's tier on the verified V1 vault, and `tiersLocked`.

## Vault state read live at block 26672216 (read-only)

The supplied interface ABI matches the verified `EWBWhaleVault` interface.

| Read | `0x7048…07529` (verified) | `0x7B9f…9A08` (clone, unverified source) |
| --- | --- | --- |
| `owner()` / `BALLET_WALLET` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` | same |
| `oracle()` | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` | same |
| `lockCount()` | **0** | **2** |
| `tiersLocked()` | **true** | **false** |
| `totalLockedFaceETH()` | **0** | **630 ETH** |
| `TOTAL_CREDIT_ETH()` | **6,391 ETH** | **6,391 ETH** |
| `creditBridge()` | not read here | `0x4e66693a6331788036E25b39d71e2aE82Be64d58` |
| `deltaVault()` | not read here | zero address |
| Lock records | none | lock 1 and lock 2 both list token IDs **636,640**, 630 ETH each; lock 1 inactive, lock 2 active |

Consequences:

- The verified `0x7048…` vault already has `tiersLocked() == true`, so fresh
  token IDs cannot be assigned tiers there. A **fresh verified deployment** of the
  vault (or the clone, with its unverified source labelled) is required before
  `setTokenTiers` can be called for the three fresh IDs.
- This ABI has **no WETH, ETH-transfer, mint, ERC-6551 or ownerOf function**:
  lock, tier and face reads are all it offers. WETH backing must be verified on
  the deployed ERC-6551 accounts/escrow with `WETH.balanceOf`, and minting the
  EWB NFT to the wallet needs the EWB collection's mint ABI — neither is in this
  vault ABI.
- Existing token IDs **636 and 640** are used by the clone's two old locks; use
  newly read/minted token IDs for the 22 / 315 / 315 rights.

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
