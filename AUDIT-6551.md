# Audit of the two ERC-6551 contracts

Read-only, against `contracts/EWBRingFence6551.sol` and
`contracts/EWBTokenBoundAccount.sol` as committed. No code was deployed or
called, and no build, test, fuzz run or formal verification was performed.

The primary collateral mechanism is restricted NFT minting rights supporting a
proposed USDC credit facility, not deposited ETH. The risks are kept apart in
`IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md`: Part A is minting-rights
control and USDC credit, and the findings below are Part B, confined to the
separate ERC-6551 ETH ring-fence — not Circle's recovery and not the USDC credit
facility.

The intended lender is **Circle, in its capacity as the USDC lender**. This audit
does not describe the lender as unknown or unspecified. Naming Circle as the lender
does not itself create an on-chain recovery path: neither contract records a
Circle-authorised recipient address, a lender entitlement, a USDC debt amount or a
settlement mechanism.

**Release remains blocked.** H-1 through H-4 must be resolved before deployment,
and Circle's identity as lender must be reflected in a verifiable on-chain
authorisation and settlement model, not merely in documentation.

## Blocking findings

**H-1 — `seize` freezes a lock's ETH without a Circle recovery path.** `seize`
sets `lienSeized = true`. After that, `withdrawLock` reverts `LienIsSeized` and
`release` reverts `LienIsSeized` too. No function transfers the seized ETH to
Circle or to another configured recovery recipient, and no function restores the
holder's withdrawal rights. The seizure mechanism therefore blocks the holder
without settling the lender's claim: it is a veto, not a recovery.

- Required fix: implement an explicitly authorised seizure-and-settlement path that
  transfers the recoverable ETH to a verified, configured Circle-authorised
  recipient, with corresponding atomic accounting updates. Alternatively,
  implement a defined expiry and recovery process. A Circle address must not be
  assumed authorised without independent verification.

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

**H-4 — forced ETH can be misallocated to a withdrawing holder.** ETH forced
into the fence outside `receive()` — `selfdestruct`, a block reward or a coinbase
payment — is not attributable to a particular lock. The invariant
`balance <= lockedFaceETH` holds only for `receive()`. Yet `withdrawLock` can
spend the contract's raw balance: it pays the lock's `faceETH` out of
`address(this).balance`, and can therefore pay that unaccounted ETH to the next
withdrawing holder. After that, `receive()` reverts `NotLockBacked` for everyone.

- Required fix: track accounted ETH separately from the raw contract balance. Pay
  only ETH recorded as backing the relevant lock. Forced or otherwise
  unaccounted ETH must not become withdrawable collateral, and must not be treated
  as Circle's recoverable amount.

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

**M-4 — Circle's lender entitlement is not represented in the contracts.**
Circle is the intended USDC lender, but neither contract records a lender identity,
a Circle-authorised recipient address, a USDC debt balance, or the relationship
between the outstanding debt and the recoverable ETH. Naming Circle in
documentation is not an on-chain entitlement: nothing in either contract gives
Circle a claim, and no function pays Circle anything, so H-1 has no fix inside the
current state either.

- Required fix: define and implement:
  - the verified Circle-authorised recipient address;
  - the USDC debt amount and outstanding balance;
  - the ETH collateral valuation and the applicable conversion or oracle rules;
  - the conditions and authorisation required to seize collateral;
  - the maximum ETH recoverable against the outstanding USDC obligation;
  - atomic settlement and accounting updates, including the treatment of any
    surplus ETH;
  - a safe process for oracle failure, repayment, release, and disputed or
    expired liens;
  - an independently defined and verified credit bridge, valuation,
    authorisation and settlement mechanism.

Nothing in either contract, or in `abi/EWBWhaleVault.json`, establishes that
Circle has received ETH, that USDC has been issued, or that the recorded face
value is immediately borrowable. The ABI represents the minting-rights lock
architecture and the recorded collateral valuation; actual ETH backing, deployed
operation, Circle authorisation and available borrowing capacity are separate
verification requirements. `MINTING-RIGHTS-FACE.md` holds the whole record.

## The recorded face, the collateral and the obligation

The 630 ETH is an **ETH-denominated recorded face value** — not a claim that 630
ETH has been deposited or is held. The underlying collateral architecture starts
with NFT minting rights: tiers are assigned to token IDs, ETH and USD face values
are calculated by the vault's configured valuation mechanism, and a lock records
its token IDs, face values, timestamp, expiry, active status and purpose through
`lockMintingRights`. The recorded ETH face is therefore distinct from ETH
actually deposited into a contract.

The separate ERC-6551 ring-fence is intended to govern ETH associated with its
own locks. Its recorded 630 ETH face must **not** be represented as cash
collateral, ETH reserves or funds available to Circle.

The collateral is **ETH**; the lender's obligation is **denominated in USDC**.
The contracts must not assume a 1:1 relationship between ETH and USDC. Any
recoverable amount must be determined by an explicitly defined and appropriately
protected valuation mechanism, not by treating a USDC figure as an ETH figure.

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

It is a static source review of the two named files, not a formal verification or
a fuzz run: there is no shell here, so neither `forge build` nor a test was run.
It does not cover `src/EWBWhaleVaultV2Reconstructed.sol` (a labelled
reconstruction, not a claim about the deployed code). No deployment is
recommended or authorised by this document.
