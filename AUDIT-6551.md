# Audit of the two ERC-6551 contracts

Read-only, against `contracts/EWBRingFence6551.sol` and
`contracts/EWBTokenBoundAccount.sol` as committed. No code was deployed or called.
Four of the findings below can strand ETH; they are the ones to settle first.

## Blocking findings

**H-1 — `seize` freezes a lock's ETH with no way out.** `seize` sets
`lienSeized = true`, and after that `withdrawLock` reverts `LienIsSeized` and
`release` reverts `LienIsSeized` too. There is no function a lender can call to
take the ETH, and no function the holder can call to clear the lien. A seizure is
a veto, not a recovery: it stops the holder and pays nobody.

- Fix: either a lender-side function that sends the seized `faceETH` to the lender
  (and clears the lien), or let the seized state expire.

**H-2 — `release` strands the ETH.** `release` sets `r.released = true` and
reduces `lockedFaceETH -= r.faceETH`, but it sends nothing. The ETH stays in the
fence, `withdrawLock` then reverts `AlreadyReleased` for that lock, and
`unbackedETH()` is > 0 for the rest of the contract's life.

- Fix: do not reduce `lockedFaceETH` in `release` unless the ETH leaves, or make
  `release` call the same transfer as `withdrawLock`.

**H-3 — `withdrawLock` can become permanently unreachable.** It gates on
`msg.sender == _ownerOf(tokenContract, tokenId)`, and `_ownerOf` returns
`address(0)` on any staticcall failure — a revert, an out-of-gas, or a token
contract that is not ERC-721. `address(0)` can never be `msg.sender`, so the
lock's ETH is stuck, with no owner path back.

- Fix: read the holder once, at `lock`, and store it; or treat an unreadable
  `ownerOf` as a revert rather than a zero.

**H-4 — forced ETH breaks the only rule and is paid to the next holder.** The
invariant `balance <= lockedFaceETH` holds for `receive()`, but any contract can
`selfdestruct` ETH into the fence without calling it. That ETH is not the lock
tokens' ETH, yet `withdrawLock` spends `min(amount, balance)` and pays it to
whoever withdraws next — and after that `receive()` reverts `NotLockBacked` for
everyone.

- Fix: track ETH by accounting (`receivedETH += msg.value`) and pay out only what
  `receive()` recorded, never `address(this).balance`; do not revert `receive()`
  on excess, record it as `unbackedETH()` instead.

## Medium findings

**M-1 — `withdrawLock` has no reentrancy guard and forwards all gas.** The
checks-effects order on the same lock is right (`r.released` is set before the
`call`), but `call(gas(), caller(), …)` gives a contract holder all the gas and a
reentry path into any other lock. The owner is one wallet, so a holder who is
also the owner can reenter `lock` during the call. Add a `nonReentrant` lock, or
send the ETH with a pull pattern.

**M-2 — `lock` records any `(tokenContract, tokenId)`.** The ERC-6551 registry
does not check ERC-721, and `lock` neither reads `ownerOf` nor checks the token
exists. The `NotBound` check only runs when the account has code, and it compares
the footer rather than a holder. Any pair can be recorded as locked; only the
owner can do it, but a typo is permanent (`AlreadyLocked`).

**M-3 — a released lock can never be locked again.** `lock` reverts
`AlreadyLocked` whenever `lockedAt != 0`, and `release` leaves `lockedAt` set. If
that is deliberate (a lock ID is spent once, as on `EWBLendPool`), it should say
so; if not, it is a bug.

**M-4 — no lender receives anything.** Nothing in the contract records a lender
address, and no function pays one. H-1 has no fix inside the current state either.

## Low findings

- **L-1 — `supportsInterface` on the fence** answers ERC-165 only and is unused;
  harmless, but the fence is not a token-bound account.
- **L-2 — `execute` allows `to == address(this)`**, so the account can call
  itself recursively; `++state` is inside `unchecked`, so it wraps silently.
- **L-3 — `isValidSignature` takes the holder at face value**: if the token
  holder is a contract, a signature it produces is accepted without an ERC-1271
  check in turn. `s` is bounded (< half order) and `v` is normalised, which is
  right; a contract holder is the gap.
- **L-4 — the account deployed directly is unusable.** `token()` reads the footer
  at `0x4d`, which only exists in the ERC-1167 proxy the registry builds. An
  implementation deployed on its own reads zeros, so `owner()` is zero and
  `execute` always reverts. ETH sent to that implementation is stuck.

## What the audit does not claim

It is a reading of two files, not a formal verification or a fuzz run: there is no
shell here, so neither `forge build` nor a test was run. It does not cover
`src/EWBWhaleVaultV2Reconstructed.sol` (a labelled reconstruction, not a claim
about the deployed code).
