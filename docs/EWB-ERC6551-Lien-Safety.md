# ERC-6551 account lien safety — review outcome and fixes

Status: source and fork tests only; financial HOLD. Nothing is signed,
broadcast or deployed, and no contract address is changed.

## Findings from the security review

| Protection | Before this change | Now |
| --- | --- | --- |
| Token-bound ownership mechanism | checks out (registry binding, `owner()`, `isValidSigner`, holder-only `execute`) | unchanged, covered by a fork test |
| Direct withdrawal below the WETH lien | `execute` refused a drop below `lienWETH` | unchanged, covered by a fork test |
| Existing WETH allowance bypass | **open** — an allowance granted before `setLien` could pull WETH out below the lien afterwards | closed: every approved WETH spender is recorded when the approval goes out through `execute` or `claimLien`, and `setLien` refuses while any recorded spender still has a non-zero allowance |
| New WETH allowance bypass | **open** — `execute` could grant a WETH allowance after the balance check, letting the spender drain later | closed: while `lienWETH != 0`, `execute` refuses any WETH `approve` / `increaseAllowance` call |
| Lender recovery limited to the lien amount | **open** — `claimLien` released the lien and could move any value or call any target | closed: `claimLien` caps the value taken in that call (WETH balance decrease plus ETH sent) at the lien amount |

## What changed in `contracts/EWBTokenBoundAccount.sol`

- New state: `_wethSpenders` and `_wethSpenderKnown` (spenders approved on WETH
  through this account), with `wethSpenderCount()` and `wethSpenderAt(uint256)`.
- New errors: `WethAllowanceActive(spender, allowance)`,
  `WethAllowanceLocked(spender)`, `AboveLien(taken, lien)`.
- `setLien` checks `WETH.allowance(this, spender) == 0` for every recorded spender
  before the lien is set.
- `execute` refuses a WETH `approve` / `increaseAllowance` call while the lien is
  set, and records the spender when the approval succeeds with no lien.
- `claimLien` snapshots the WETH and ETH balances, and after its call requires
  that the WETH decrease plus the ETH sent does not exceed the lien amount.

## Fork tests — `test/EWBLienSafetyFork.t.sol`

Genuine Mainnet fork: canonical ERC-6551 registry
`0x000000006551c19487814612e58FE06813775758`, EWB NFT
`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` (token 636), WETH
`0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2`.

- `testForkTokenBoundOwnershipMechanism` — PASS
- `testForkDirectWithdrawalBelowLienReverts` — PASS
- `testForkExistingWethAllowanceBlocked` — PASS
- `testForkNewWethAllowanceDuringLienReverts` — PASS
- `testForkLenderRecoveryLimitedToLien` — PASS

Run record: GitHub Actions run 52235352824, job 161532301288, branch
`feat/lien-safety`, commit `0dabe45`, fork block **26,726,865**. The suite:
5 of 5 lien tests passed; full suite 161 passed, 0 failed, 3 skipped (164).
Nothing was signed or sent; a fork test changes only the fork.

## What is not covered

- The implementation is still **not deployed**; the recorded implementation
  `0xCe3f…f0FC` and the 636/640 accounts `0x58Ab…EbeF` / `0xcd4f…DC0A` still
  have no code.
- The unminted rights (#761, #871) have no account yet; an account needs a
  minted token ID to be created through the registry.
- The tests use token 636 on a fork; the lien logic is token-agnostic, but no
  real account holds WETH yet.
- No Ballet signing package or deployment of the implementation is included.
