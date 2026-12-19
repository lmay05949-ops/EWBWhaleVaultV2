# ERC-6551 accounts and the 630 ETH ring-fence around Vault 2

Two contracts were created in `contracts/`, and neither has been compiled, tested
or deployed from here: there is no shell on this device.

| File | What it is |
| --- | --- |
| `contracts/EWBTokenBoundAccount.sol` | an ERC-6551 account: `token()`, `state()`, `isValidSigner()`, `execute()`, ERC-1271, receive |
| `contracts/EWBRingFence6551.sol` | the ring-fence: `lock`, `release`, `seize`, and the 630 ETH cap |

## 1. What the standard fixes, and what is taken from it

From EIP-6551 itself:

- **the registry is canonical** at
  `0x000000006551c19487814612e58FE06813775758`, deployed through Nick's Factory
  at `0x4e59b44847b379578588920cA78FbF26c0B4956C`. This project **calls** it and
  does not deploy a second one.
- **the account footer is constant**: salt at `0x2d`, chainId `0x4d`, tokenContract
  `0x6d`, tokenId `0x8d`, appended to the ERC-1167 proxy. `token()` copies it back
  with `extcodecopy(address(), …, 0x4d, 0x60)` — the standard's own read.
- **the interface ids**: ERC-165 `0x01ffc9a7`, `IERC6551Account` `0x6faff5f1`,
  `IERC6551Executable` `0x51945447`, the `isValidSigner` magic `0x523e3260`, and
  ERC-1271 `0x1626ba7e`.
- **the holder is the signer**: `owner()` is `IERC721(tokenContract).ownerOf(tokenId)`,
  and only when `chainId == block.chainid`.

## 2. What the ring-fence records

- **the account per token** comes from the registry's `createAccount`, and the fence
  reads the account's own `token()` back: a mismatch reverts `NotBound`. `lock`
  reads and stores the token's `ownerOf` at lock and refuses a zero holder
  (`NoHolder`); the stored holder, not a later `ownerOf` call, gates the withdrawal.
- **the 630 ETH ring-fence** is a cap on the sum of face locked across every
  token: `lockedFaceETH + faceETH <= 630 ether`, or `AboveRingFence`.
- **Vault 2 is a constant**, `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08`. This
  contract does **not read or change it**: a tie to the vault's own state needs a
  read of its `lockCount()` and its tier set, and that is not in this contract.
- **a seizure is a flag**, as on `EWBLendPool.seize`: only the owner, only past
  `expiresAt`, once, and it moves no token and takes no custody. The seized ETH
  is paid only when the owner calls `settleSeizure`, which pays the configured
  `seizureRecipient` (owner-set, non-zero; no address is assumed to be
  Circle-authorised) and updates the accounting in the same call.
- **withdrawLock and release pay the ERC-6551 account**, the account recorded at
  lock, not the holder's EOA. The holder calls `withdrawLock`; the owner calls
  `release`. `release` transfers the lock's ETH and reduces `lockedFaceETH` in
  the same call, so nothing is stranded.
- **release reverts while the lien is seized**, and a released lock cannot be seized.
- **accountedETH is the only ETH paid out.** `receive()` tracks the ETH received
  up to the locked face; forced ETH (`selfdestruct`, coinbase) is not counted and
  is never paid as a lock's face. `backedETH()` is
  `min(accountedETH, lockedFaceETH, balance)` and `unbackedETH()` reports the rest.
- **withdrawLock, release, settleSeizure and lock are non-reentrant.**

## 3. The two tokens, and the exclusion they reverse

The two token IDs are **constructor of the call, not a constant**: `lock(tokenContract,
tokenId, …)` takes them as arguments, so nothing in this repository writes `636` or
`640` down.

That matters because `EWB-Lock-Adapter` has held that pair as **excluded** — its
`creditline-reads`, `fork-check` and `audit-build` scripts refuse to read or record
lock IDs 636 and 640, and `docs/EWB-Refusal-636-640.md` records why. Locking them
here is the owner's decision to lift that exclusion, and it is recorded as a change
of decision, not as a silent one. Until the owner says so, the contract is written
so that **any** two tokens can be passed in, and 636/640 is only the example.

## 4. To make it run

```sh
forge build
forge test            # test/EWB6551.t.sol — no imports, no lib needed
```

Neither contract imports OpenZeppelin or forge-std; both are self-contained, so they
compile without `lib/`. Deploying them is the owner's — the ring-fence is a new
contract beside Vault 2, and Vault 2 itself is not modified. A read-only Mainnet
fork test (`testForkWithdrawReachesERC6551Account`) runs when `FORK_RPC_URL` is
set and proves on the canonical registry that `withdrawLock` pays the ERC-6551
account, not the holder's EOA. `FIX-6551.md` records what changed and what is
still the owner's to deploy.


## 5. ETH only, from the lock tokens only

The fence's asset is **ETH, not WETH, and no USDC** — it holds no token at all.
Three rules keep the ETH sourced from the lock tokens and nowhere else:

- `receive()` accepts ETH only while `accountedETH + msg.value <= lockedFaceETH`;
  anything above the locked face reverts `NotLockBacked`, so ETH from outside the
  locks cannot enter as accounted backing.
- `withdrawLock(tokenContract, tokenId)` returns **one** lock's `faceETH` in
  ETH — to the lock's **ERC-6551 account** only, once, called by the holder
  recorded at lock, and not while a lien is seized. It reverts `NotLockBacked` if
  the accounted ETH is short, and the transfer is one type-2 `CALL`.
- `release(tokenContract, tokenId)` (owner only) pays the same account and
  reduces `lockedFaceETH` and `accountedETH` in the same call.
- `settleSeizure(tokenContract, tokenId)` (owner only, after `seize`) pays the
  configured `seizureRecipient` once and reduces the same accounting.
- `backedETH()` is `min(accountedETH, lockedFaceETH, balance)`, and
  `unbackedETH()` is the ETH held above that — 0 while only accounted ETH is
  held. Forced ETH is reported and never paid to a holder or recipient.

No WETH, no `withdraw`, no `approve` and no USDC path exists in this contract:
0.03 ETH sits in the V2 bridge, not here, and the fence never reads it.


## 6. The account is the wallet, and the order that avoids a cycle

The ERC-6551 account **is the wallet**: it holds the token and spends it. One
consequence has to be handled before the token moves in — the standard's own
ownership cycle (EIP-6551, "Ownership Cycles"): a token transferred into its own
token-bound account makes both the token and everything in the account unreachable.

So the order is fixed, and it is three steps:

1. **Create the account** while the token is still held by the EOA — `owner()` is
   the EOA at this moment.
2. **Set the signer**, as the EOA: `setSigner(EOA)` on the account, allowed
   because `msg.sender == owner()` is true while the token is with the EOA. This is
   the step the standard's "granting signing permissions to other non-holder
   accounts" allows.
3. **Transfer the token into the account.** `owner()` is now the account itself,
   and the signer named in step 2 is the one that can still call `execute` and
   `isValidSigner`. Without step 2, nobody could: `owner()` would be the account
   and `signer` zero.

`setSigner` is callable by the holder or the current signer, so it can be changed
or cleared afterwards. `isValidSigner` answers the magic value for the signer, and
`isValidSignature` accepts a signature by either the holder or the signer.
