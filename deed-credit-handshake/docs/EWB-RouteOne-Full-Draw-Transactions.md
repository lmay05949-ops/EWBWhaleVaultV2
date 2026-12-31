# Route One — full transaction sequence for the 10,000 USDC drawdown

Status: **unsigned / not deployed.** Chain at block 26,751,608: Ballet
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` nonce 716 (untouched), nothing
pending, WETH 0 and ETH 0.014300 at Ballet, `borrowAllowance(Ballet,
0x2E4C…2738D)` 10,000,000,000, no code at any predicted address; oracle floor
still stale until step 1.

Wrapper creation sha256 `bc5cf7e5d0ef6f947f2eda5d63db3d3920e5d9235bf99d20407526ad8a6ffef6`
(runtime `651387b2…33c0`, standard-json-input `4b6d31d7…662d`), from the job
log of run 53004196038 on commit `15c9f19`, whose contract sources are identical
to `8bbca93`.

Fixed addresses (Ethereum Mainnet, chainId 1):

| Thing | Address |
| --- | --- |
| Ballet (signer, debtor, beneficiary) | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| EWBGorillaOracle | `0x5a82a37899219f58cbd21D7F1873554eb5A21bEe` |
| EWB NFT | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| Aave Pool | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| aWETH | `0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8` |
| USDC variable debt token | `0x72E95b8931767C79bA4EeE721354d6E99a61D004` |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |

Values only you can supply before the calldata is final:
`wethProvider` address (Ballet `0xc82A…46cf` is now permitted as provider by
this revision; it was previously rejected in the constructor); the three
32-byte hashes (deed, evidence, terms);
the chosen `expiry` and `deadline`; the deployed vault address `V` and wrapper
address `W` (computed from nonce / read from receipts).

## 0. Cap the Section 6c delegation — Ballet (nonce 716)

`to 0x72E95b8931767C79bA4EeE721354d6E99a61D004`, `approveDelegation(address
delegatee, uint256 amount)` selector `0xc04a8a10`, delegatee
`0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`, amount `855162000` (≤ the cap the
wrapper enforces):

```
0xc04a8a10 + 32-byte 0x2E4C…2738D + 0000000000000000000000000000000000000000000000000000000032f8bc90
```

(`855162000` = `0x32F8BC90`.) This transaction comes first so that the nonce
predictions below hold; it may be sent at any time before step 8.

## 1. Oracle floor — Ballet

`to 0x5a82a37899219f58cbd21D7F1873554eb5A21bEe`, value 0, data:

```
0x3f38a36d0000000000000000000000000000000000000000000000111380cf0ef80c0000
```

(`setManualFloor(315e18)` — 315 ETH, fresh for 604,800 s; keep `ewbPool` unset.)

## 2. Deploy the fresh WhaleVault — Ballet (contract creation)

data = `creation.hex` from the `fresh-whale-vault-build` artifact, followed by
the constructor word:

```
0x0000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee
```

If this is nonce 718 the new vault address `V` is
`0x12ef80959BcA4E9144f4cb8d526ccf3FdcbB21bB`; otherwise use the receipt's
`contractAddress`. Read `extcodehash(V)` (it equals
`0x707a799d742699c8cc9de97dbeef46d02638919c3407b73f2a880c961fbf0e27` only if the
bytecode matches V1).

## 3. Tier the rights — Ballet

`to V`, data (fixed, `setTokenTiers([761,871],[0,0])`):

```
0x4cbc311e000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000a0000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000002f90000000000000000000000000000000000000000000000000000000000000367000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
```

## 4. Lock the rights — Ballet

`to V`, `lockMintingRights(uint256[] tokenIds, string purpose, uint256 expiresAt)`,
selector `0xe87d55fa`. Choose the lock expiry with a margin above the deed term
(the wrapper requires `deedExpiry >= bindTime + 730 days` and `lockExpiry >=
deedExpiry`): e.g. lock `expiresAt` = bind time + 790 days. Purpose (visible on
Etherscan): `EWB Deed Security Pledge | deed=0x<deedHash> | evidence=0x<evidenceHash>`.
Build the calldata with ethers:

```js
new Interface(['function lockMintingRights(uint256[],string,uint256)'])
  .encodeFunctionData('lockMintingRights',
    [[761, 871], 'EWB Deed Security Pledge | deed=0x… | evidence=0x…', lockExpiry]);
```

Expected result: `lockCount` 1 → **lock ID 1**, face 630 ETH.

## 5. Deploy the Route One wrapper — Ballet (contract creation)

`EWBRouteOneFundingWrapper` creation bytecode from the `route-one-unsigned-build`
Hardhat artifact, constructor abi-encoded:

```
(address whale_ = V, address wethProvider_, bytes32 whaleHash_ = extcodehash(V),
 bytes32 nftHash_ = 0xacb480097f75fa7290e6eef4227fa551055523d36b968ae5a62a5b844e02fae0)
```

Record the receipt's `contractAddress` as `W`.

## 6. Provider wallet — WETH approval and funding consent

6a. `to WETH 0xC02a…6Cc2`, `approve(address,uint256)` selector `0x095ea7b3`,
spender `W`, **over-collateralised amount: 20 WETH (`20e18`)** — not the bare
minimum. At the block 26,723,411 Aave prices (WETH $1,604.67, USDC $0.99976,
liquidation threshold 84%) the 10,000 USDC draw needs 14.8341 WETH for exactly
HF 2.0; 15 WETH gives only HF 2.022, 16 → 2.157, 18 → 2.427, **20 → 2.697**.
With 20 WETH the ETH price can fall about 26% before the wrapper's HF ≥ 2.0
check at draw would fail (Aave liquidation is at HF 1.0). Recompute live on the
day: `WETH = HF × 10,000 × USDC price / 0.84 / WETH price`. Example data layout:
`0x095ea7b3` + 32-byte `W` + 32-byte amount.

6b. Compute the EIP-712 digest (read-only):
`W.agreementDigest([deedHash, evidenceHash, termsHash, 1, expiry, deadline])`
where `expiry` ≤ lock expiry and `expiry ≥ bindTime + 730 days`, and
`deadline` is between now and `expiry`.

6c. `to W`, `authorizeFunding(bytes32 digest, uint256 amount)` selector
`0x04e70660`: `digest` (32 bytes) followed by `amount` (20e18). Caller must be
`wethProvider`. This is the lender's on-chain consent; `amount` is the exact
WETH the wrapper pulls and supplies in step 8.

## 7. USDC delegation — Ballet

`to 0x72E95b8931767C79bA4EeE721354d6E99a61D004`,
`approveDelegation(address delegatee, uint256 amount)` selector `0xc04a8a10`,
delegatee = `W`, amount = `10000000000` (exactly 10,000 USDC):

```
0xc04a8a10 + 32-byte W + 00000000000000000000000000000000000000000000000000000002540be400
```

## 8. The drawdown — Ballet, one transaction

`to W`, `bindAndDrawAsBallet((bytes32 deedHash, bytes32 evidenceHash,
bytes32 termsHash, uint256 lockId, uint256 expiry, uint256 deadline))`,
selector `0xc0f7bc13`, data = selector + six 32-byte words in that order, with
`lockId = 1` and the exact same `expiry`/`deadline`/hashes used in step 6.
Effect atomically: binds the deed, pulls 20 WETH from the provider, approves the
Pool, `supply(WETH, amount, Ballet, 0)`, checks oracle + lock + delegation +
HF ≥ 2.0, `borrow(USDC, 10000000000, 2, 0, Ballet)`, transfers 10,000 USDC to
Ballet. Any failure reverts the whole transaction.

After it mines: Ballet holds 10,000 USDC; its Aave account carries 10,000 USDC
variable debt and ~20 aWETH (HF ≈ 2.70 at the prices above); `cumulativeDrawn` =
10,000, `remainingFacility` = 0.

## On-chain handshake assertions

Beyond the vault, oracle, delegation and capacity checks, the wrapper asserts in
`_configuration()` that the Pool's `ADDRESSES_PROVIDER()` equals Aave V3
Ethereum `0x2f39d218133AFaB8F2B819B1066c7E434Ad94E9e`, and in `_credit()` that
the provider's E-Mode is 0 (`getUserEMode(provider) == 0`), that the USDC reserve
is active, not frozen, not paused and borrowing-enabled (`getConfiguration(USDC)`
bits 56/57/58/60 — live at block 26,751,453: active 1, frozen 0, borrowing 1,
paused 0; Ballet E-Mode 0), and the **Section 6c delegatee-only cap**:
`borrowAllowance(provider, 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D) <=
855162000`, otherwise it reverts `Section6cCapExceeded`. The wrapper's own
allowance must still equal `10,000,000,000` exactly.

Because Ballet's allowance to `0x2E4C…2738D` read `10,000,000,000` at block
26,751,499, Ballet must first reduce it with `approveDelegation(0x2E4C…2738D, 855162000)`
(or 0) on `0x72E9…D004` — an extra Ballet transaction before step 8:

## 9. Repay (later, Ballet)

`USDC.approve(Pool 0x8787…A4E2, owed)` then
`Pool.repay(USDC, owed, 2, 0xc82A…46cf)` with `owed` = live
`balanceOf(Ballet)` on the variable debt token (principal + interest).
