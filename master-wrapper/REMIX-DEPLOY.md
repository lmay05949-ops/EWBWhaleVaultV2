# EWBMasterWrapper — Remix deploy and Etherscan verify

Source: `contracts/EWBMasterWrapper.sol`. It has no imports, so it can be pasted
into Remix as one file.

## Compiler settings (must match the published build)

| Setting | Value |
| --- | --- |
| Compiler | 0.8.19+commit.7dd6d404 |
| Optimizer | enabled, 200 runs |
| EVM version | paris |
| Via IR | false |

The output must match `master-wrapper/build/creation.hex`; its hash is in
`master-wrapper/build/sha256.txt` (published by `master-wrapper-build`).
Current build (source at `ad29cb4`, artifacts at `937e97c`): creation
`d1d4bc53c4a90441626fc29baf98028549267a355373e3513021576fc0dade2d`, runtime-template
`ec2d9484fe594c77f38ef7f2b2793cd1a599486c6b07c9341257861ebdcb3073`, standard-json-input
`6d83c8e6778e8c2388fe1aa42a455ad417adadfbde7586baad4ac4b8f3cae230`.
Etherscan's verification uses `master-wrapper/build/standard-json-input.json`,
contract name `contracts/EWBMasterWrapper.sol:EWBMasterWrapper`.

## Constructor (10 arguments, in this order)

| # | Argument | Value |
| --- | --- | --- |
| 1 | `pool_` | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| 2 | `usdc_` | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| 3 | `usdcDebt_` | `0x72E95b8931767C79bA4EeE721354d6E99a61D004` |
| 4 | `weth_` | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |
| 5 | `wethDebt_` | `0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE` |
| 6 | `oracle_` | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` |
| 7 | `whale_` | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` |
| 8 | `nft_` | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| 9 | `deedAccount_` | `0xF5e0704FA954BD2c99f85D42dD7a5c3d37856a0e` |
| 10 | `creditor_` | **to be named** — the deed controller; may be Ballet for a self-administered deed; not the Aave Pool (it cannot call `acceptDeed`) |

The constructor reverts `Configuration()` if any argument is zero, or if either
debt token's `POOL()` or
`UNDERLYING_ASSET_ADDRESS()` does not match.

## Remix steps

1. New file `EWBMasterWrapper.sol`; paste the whole contract; compile with the
   settings above.
2. Deploy & Run → Environment **Injected Provider (Ballet wallet)** → contract
   `EWBMasterWrapper` → paste the ten values comma-separated in the order above
   → Deploy.
3. Record the contract address from the receipt.

## Etherscan verification

Verify → **Solidity (Standard-Json-Input)**:

- Compiler: 0.8.19+commit.7dd6d404
- Contract: `contracts/EWBMasterWrapper.sol:EWBMasterWrapper`
- Standard JSON: `master-wrapper/build/standard-json-input.json`
- Constructor arguments ABI-encoded (10 words of 32 bytes, in order):

```
cast abi-encode "constructor(address,address,address,address,address,address,address,address,address,address)" \
 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2 \
 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48 \
 0x72E95b8931767C79bA4EeE721354d6E99a61D004 \
 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 \
 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE \
 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe \
 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08 \
 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4 \
 0xF5e0704FA954BD2c99f85D42dD7a5c3d37856a0e \
 <creditor>
```

## After deploy (before any draw)

1. Creditor calls `acceptDeed(0x36313309a16912a3c87783e3fa178114e30e3ced6e7e3913385e376f05fb3252, rightsRoot)`.
2. Ballet supplies WETH to its own Aave account: `Pool.supply(WETH, amount, Ballet, 0)`.
3. Ballet delegates borrowing to the deployed wrapper: `approveDelegation(<wrapper>, amount)` on `0x72E95b8931767C79bA4EeE721354d6E99a61D004`.
4. Owner refreshes the oracle floor: `setManualFloor(x)` on `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` (≤ 50 ETH while `ewbPool` answers no TWAP).
5. Ballet calls `borrowUsdc(amount)`.
6. Read `readiness()`, `deedAccepted()`, `liveDebt()`, `releaseAllowed()`.

## Why not the Delta Neutral Vault

`0x173ee583c3263fBe41ac08B25484E9798102C12D` is `EWBDeltaNeutralVault` (verified,
0 ETH, created by `0x3f32024e79c7896AE86d49073A1ae1DB8cf64912`). It is a yield
vault with no deed acceptance, no lock check and no delegated-borrow function,
so it cannot stand in for `EWBMasterWrapper`.

## Changes in this build

- Borrows revert after `markDefault()` and after the deed is released;
  `markDefault` requires an accepted, unreleased deed.
- `repay`/`repayWeth` cap at Ballet's live variable debt, accept
  `type(uint256).max` to settle interest, and refund any excess.
- `releaseAllowed()` also requires Ballet's live USDC and WETH variable debt to
  be zero; Ballet cannot release while defaulted, the creditor can.
- `liveDebt()` view added; `readiness()` is false when defaulted, liquidated or
  released.
