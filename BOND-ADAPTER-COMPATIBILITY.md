# V2 bond adapter — compatibility audit (read-only)

Check of the proposed bond adapter against the deployed pointers and permissions
in the sources and the recorded reads. Nothing deployed, signed, funded or
moved. The adapter does not exist yet.

## 1. The deployed pointers (fixed, not re-pointable)

| Contract | Pointer | Value | Changeable? |
| --- | --- | --- | --- |
| EWBWhaleVault V1 `0x7048…07529` | `creditBridge()` | `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41` (not the verified bridge) | no setter in the verified ABI |
| EWBWhaleVault V1 | `lockCount()` / `tiersLocked()` | 0 / true | — |
| V2 clone `0x7B9f…9A08` (unverified source) | `creditBridge()` / `deltaVault()` | `0x4e66693a6331788036E25b39d71e2aE82Be64d58` / `0x6EF4…9D41` | unknown (no verified source) |
| V2 clone | `lockCount()` / lock 2 | 2; active; `[636, 640]`; 630 ETH; no expiry; "EWB-V2-Epic-Collateral" | — |
| EWBMintingRightsVault `0x2E4C…2738D` | `whaleVault()` | `0x7048…07529` (V1) | immutable in its verified source (Sourcify 47187606) |
| EWBCreditBridge `0xb414…BA57` | `whaleVault()` / `deltaVault()` | `0x2E4C…2738D` / `0x173ee…C12D` | immutable |
| Delta Neutral Vault `0x173ee…C12D` | — | no `borrow`, no `approveDelegation`, no minting-rights pointer | verified source (51286011) |

Consequences for an adapter that "recognises the existing V2 lock":

- The minting vault reads its lock from **V1** (`whaleVault()` immutable =
  `0x7048…`), whose `lockCount()` is 0. The V2 clone's lock 2 cannot be seen
  through it; `borrowUSDC` will revert at its token-locked gate.
- The verified bridge is pinned to the minting vault and the delta vault; it
  cannot be pointed at the clone or at an adapter.
- An adapter therefore has to be **the borrowing contract itself** (the account
  that calls the Pool): it reads the V2 clone's lock record, checks ownership
  and holds (or routes) the collateral; it cannot reuse the minting vault's
  `borrowUSDC` path.

## 2. What the adapter can read from the V2 clone

- `tokenIdLocked(636)` / `(640)` = true, `tokenIdToLockId(636)` / `(640)` = 2,
  `getLock(2)` = `[636, 640]`, face 630 ETH, active, no expiry.
- `ownerOf` of 636 and 640 — must read the owner wallet `0xc82A…46cf` (the
  collection is `0x0c06…e3A4`); the record is a rights lock, not ownership.
- The clone's source is **unverified**: any function the adapter relies on
  beyond the observed ABI is an assumption until verified against bytecode.
  636/640 also read `assigned = false` on V1 and `tiersLocked() = true` there,
  so nothing can be attached to V1 without a new tier table.

## 3. Existing liquidation / release permissions

- V1 and the V2 clone: `unlockMintingRights(lockId)` is **owner-only**
  (`0xc82A…46cf`). No lien, no claim and no debt check exist in the deployed
  vault; the owner can unlock without any adapter's consent. That is an
  off-chain covenant, not enforceable security, unless the rights are held by
  a contract that gates the unlock.
- `EWBDrawdownVault` (prototype) **freezes 636 and 640**: `FROZEN_LOCK_1 =
  636`, `FROZEN_LOCK_2 = 640` — it excludes exactly the two tokens of the V2
  lock. A new adapter must not inherit those constants.
- `EWBDrawdownVault.MIN_HEALTH_FACTOR = 1.5e18` (not 2.0); its `deployLongLeg`
  is payable and needs real ETH (`msg.value == amountETH`) — the 630 ETH face
  converts to no WETH by itself.
- `EWBMintingRightsVault.autoRepay` is callable only by its owner or
  `deltaVault`; repayment cannot be driven from an unrelated adapter.

## 4. What the adapter must provide

1. Read V2 clone lock 2 (`[636, 640]`, 630 ETH face) and verify `ownerOf` is
   the owner wallet; never unlock, move or re-lock the NFTs.
2. Hold real WETH collateral on the account that carries the debt (the adapter
   itself, if it borrows with `onBehalfOf = address(this)`) — funded separately,
   not from the recorded face.
3. Borrow USDC and send it to `0xc82A…46cf` (or the Revolut address if the
   native-ETH route is chosen); record debt in the same units (6-dec USDC vs
   18-dec ETH — the legacy minting vault's LTV check mixed them by 1e12).
4. Establish the security: the only enforceable routes are a contract holding
   the rights (a fresh lock in a vault the adapter controls) or a contractual
   covenant from the owner wallet — the deployed vaults have no lien.
5. Keep the Aave route and the private-lender route distinct: the WETH→aWETH
   collateral route is the drawdown prototype's; the delta vault's is
   ETH→stETH→wstETH; the USDC variable debt token is neither and cannot
   substitute for funded WETH.

## 5. Verified on-chain reads (block 26681218, PublicNode)

Bridge `0xb414…` ETH 0; delegator `0x173ee…` ETH 0; delegatee `0x2E4C…` ETH 0;
wallet ETH 0.037538068908279146; Aave account data (collateral / debt /
available) 0 / 0 / 0 on all three; aEthWETH and WETH balances 0; USDC
delegation allowances 0 on all three pairs; wallet USDC 1.324975; USDC variable
debt token `0x72e95b8931767c79ba4eee721354d6e99a61d004` (40-hex) name
"Aave Ethereum Variable Debt USDC".

Nothing signed, deployed, funded or transferred.
