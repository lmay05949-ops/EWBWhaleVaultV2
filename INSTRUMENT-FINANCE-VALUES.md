# Instrument and finance values — EWBWhaleVaultV2

Status: **HOLD**. Source only: `test/ForkInstrumentFinance.t.sol` compiles with
solc 0.8.19 (optimizer 200, evm `paris`, 0 errors); the Mainnet-fork suite has
not been run here (no forge in this environment; GitHub Actions billing is
blocked). No deployment, signature, approval, transfer or broadcast.

The suite turns the approved rights into instrument and finance figures on a
Mainnet fork, reading the real collection, the real Chainlink ETH/USD feed,
the real USDC and the canonical ERC-6551 registry, and emits each figure as an
event (and asserts it against the contract formula):

- `testForkRightsInstrumentOnMainnet` — face in ETH and USD for 4283 (22 ETH),
  5919 and 6037 (315 ETH each), 652 ETH total; 9332 / 9246 / 8949 read the
  same 315 / 315 / 22 ETH face.
- `testForkUsdcInstrumentOnMainnet` — Atomic ERC-6551 token supply = the
  owner wallet's live USDC read × 1e12 (1:1 USDC backing, no USDC moved).
- `testForkFinanceCapacityOnMainnet` — `maxCreditForLock` at 81% LTV, the
  per-lock 200,000 USDC cap, total drawable under the cap, shortfall to a
  1,000,000 USDC facility, and the ETH/USD price at which 1,000,000 USDC is
  covered.
- `testForkFinance4283WithRealUsdcOnMainnet` — a real 1 USDC loan against
  4283 from the owner's own USDC, with `deployedForLock` and
  `requiredFaceETH` (state-driven; runs only when the owner wallet holds 4283
  and at least 1 USDC at the fork block; the 22 ETH backing is placed in the
  right's own account on the fork only, as the canonical ERC-6551 accounts
  have no code on Mainnet today).

## Live Mainnet reads at block 26,681,676 (not a fork run)

Values from the live Mainnet reads: Chainlink ETH/USD answer
`147,890,838,609` (8 decimals = **$1,478.90838609 per ETH**); owner wallet
USDC `1,324,975` base units (**1.324975 USDC**); owner wallet holds 4283,
5919, 6037, 6234, 9332, 9246, 8949, 636 and 640.

| Item | Value |
| --- | ---: |
| Face, 4283 (22 ETH) | $32,535.98449398 |
| Face, each 315 ETH right | $465,856.14161835 |
| Face, 652 ETH total | $964,248.26773068 |
| 81% LTV credit, 22 ETH right | 26,354.147440 USDC |
| 81% LTV credit, each 315 ETH right | 377,343.474710 USDC |
| 81% LTV credit, total (sum of per-lock floors) | 781,041.096860 USDC |
| Drawable under 200,000 USDC per-lock cap: 22 ETH right | 26,354.147440 USDC |
| Drawable under 200,000 USDC per-lock cap: each 315 ETH right | 200,000.000000 USDC |
| Total drawable under the cap | 426,354.147440 USDC |
| Shortfall to a 1,000,000 USDC facility | 573,645.852560 USDC |
| ETH/USD price needed for 1,000,000 USDC at 81% LTV on 652 ETH | $1,893.509050973263652201 |
| 1 USDC loan: `deployedForLock` | 0.000676174406342940 ETH |
| 1 USDC loan: `requiredFaceETH` | 0.000834783217707334 ETH |
| Atomic instrument: owner USDC backing | 1.324975 USDC |
| Atomic instrument: `totalSupply` | 1.324975 EWBA6551 (1,324,975,000,000,000,000 units) |

The per-lock 200,000 USDC cap binds on both 315 ETH rights at this price, so
the 1,000,000 USDC facility is not drawable under that cap: the cap-bound
total is 426,354.147440 USDC (about 433,742.33 USDC at the $1,893.51 reference
price), and the $1M full-LTV coverage needs an ETH/USD price of about
$1,893.51 with no lower per-lock cap or a raised `maxPerLockUsdc`.

Formulas (as the contracts compute them, floors and ceilings are integer):

- `faceUSD = faceETH * ethUsd / 1e18`
- `maxCreditUsdc = (faceUSD * ltvBps * 1e6) / (10000 * 1e18)`
- `drawable = min(maxCreditUsdc, maxPerLockUsdc)`
- `deployedForLock = ceil(usdcBase * 1e18 * 1e18 / (1e6 * ethUsd))`
- `requiredFaceETH = ceil(deployedForLock * 10000 / ltvBps)`
- `requiredEthUsdForFacility = ceil(ceil(1,000,000e6 * 1e12 * 10000 / 8100) * 1e18 / 652e18)`

The fork run's own figures come from the fork block's Chainlink answer and
the owner's USDC read at that block (emitted by the tests), not from these
live values.
