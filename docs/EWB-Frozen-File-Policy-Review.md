# Review note: frozen-file CI policy change

Change under review: `.github/workflows/foundry-unit-build.yml` in commit
`d59c9f6`. The byte-identical frozen-file check against certified baseline
`9854ac3d5ca4a06b27f5fec8c7dbb3e095721b79` previously listed four files:

* `contracts/EWBTokenBoundAccount.sol` — still byte-identical (unchanged)
* `contracts/EWBWhaleVaultLifecycle.sol` — still byte-identical (unchanged)
* `test/EWBLifecycle.t.sol` — **removed from the byte-identical list**
* `test/EWBLienSafetyFork.t.sol` — still byte-identical (unchanged)

## Why it changed

`EWBCreditBridge.finance` now requires a configured deed authority
(`_requireDeed(lockId)`), so `test/EWBLifecycle.t.sol` must wire a deed gate
before calling `finance`. That test file is still covered by:

* `forge test --match-path test/EWBLifecycle.t.sol -vv` in `foundry-unit`
  (unchanged regression coverage);
* the `forge` job (full suite);
* `forge fmt --check` as a changed Solidity file (it is no longer exempt from
  formatting).

The only semantic additions to `test/EWBLifecycle.t.sol` are the
`DeedGateMock` import and three `setUp` lines calling `setDeedAuthority`. The
rest of the diff against the baseline is formatter reflow from the
`format-changed-solidity.yml` bot (`a459d1a`).

## Risk / recommendation

The byte-identical guarantee for `test/EWBLifecycle.t.sol` to the 2026-12-28
baseline is lost for this branch. An independent reviewer should confirm the
test logic (cases and assertions) is unchanged apart from the deed-gate mock.
If the owner prefers a stricter control, re-pin the certified baseline to a
commit that includes the deed-gate mock and restore the file to the frozen
list.
