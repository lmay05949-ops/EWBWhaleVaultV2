# Deploy and verify EWBDeedCreditHandshake on Etherscan (HOLD, nothing signed)

Prepared from branch `feat/deed-credit-handshake`, commit `f882e80`. Read-only
preparation: no deployment, no signature, no broadcast. The deployer is the
owner wallet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (Ballet).

## 1. Constructor arguments (fixed, read at block 26,721,334)

| Argument | Value |
| --- | --- |
| `provider_` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (Ballet — elected delegator and debt account) |
| `whaleHash_` | `0x707a799d742699c8cc9de97dbeef46d02638919c3407b73f2a880c961fbf0e27` (keccak256 of runtime code at `0x7048…07529`, 8,562 bytes) |
| `nftHash_` | `0xacb480097f75fa7290e6eef4227fa551055523d36b968ae5a62a5b844e02fae0` (keccak256 of runtime code at `0x0c06…e3A4`, 12,260 bytes) |

ABI-encoded constructor arguments (96 bytes, append to the creation bytecode):

```
0x000000000000000000000000c82a59594560a3010f336ebe2e9cc4794dcd46cf707a799d742699c8cc9de97dbeef46d02638919c3407b73f2a880c961fbf0e27acb480097f75fa7290e6eef4227fa551055523d36b968ae5a62a5b844e02fae0
```

Deployment data = `verification/EWBDeedCreditHandshake.creation.hex` followed by
the 96 bytes above (without the leading `0x` of the second part).

## 2. Deploy

1. From Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, send the deployment
   data above as the data of a contract-creation transaction on chainId 1
   (gas from the wallet; no WETH is touched by the constructor).
2. The constructor itself requires: chainId 1; Whale V1 and NFT code hashes match
   the two arguments above; Whale V1 `owner() == Ballet` and not paused; the USDC
   debt token's `POOL()` is the Aave Pool and its underlying asset is USDC.
   It does NOT require the lock yet — that is checked on `bindDeed` / accept /
   draw.
3. Record the deployed address and transaction hash in
   `verification/EWBDeedCreditHandshake.artifact-manifest.json` (`deployedAddress`,
   `deploymentTransaction`) and in the agreement template
   (`typedDataTemplate.domain.verifyingContract`).

## 3. Verify on Etherscan (Verify & Publish)

- Chain: Ethereum Mainnet (1). Contract address: the deployed address.
- Compiler type: Solidity (Standard-Json-Input).
- Compiler version: `v0.8.19+commit.7dd6d404`, optimizer enabled, runs 200, viaIR
  true, EVM version `paris`.
- Source input: paste `verification/EWBDeedCreditHandshake.standard.json`
  (sourceInputSHA256 `fba1c41a2605f656d3b4ffa2d1b9333c71c12c3d97eb62c3c326b50ebdc49366`).
- Contract name: `contracts/EWBDeedCreditHandshake.sol:EWBDeedCreditHandshake`.
- Constructor arguments: the ABI-encoded hex in section 1.
- Expected creation size 16,603 bytes, runtime template 15,108 bytes before
  immutables are filled at deployment.

## 4. Before calling bindAndDrawAsBallet (10,000 USDC first draw)

- Deed lock on Whale V1 `0x7048…07529`: tiers assigned Epic (0) to token
  IDs 761 and 871, then `lockMintingRights([761, 871], purpose, expiresAt)` with
  `expiresAt ≥ now + 730 days` and face 630 ETH. At block 26,721,306: `lockCount`
  0, both tokens untiered, unlocked, `tokenIdToLockId` 0 — every draw reverts
  `InvalidSecurity` until this exists.
- EWB oracle fresh: `EWBGorillaOracle 0x5A82…1bEe` must answer `getFloorPriceETH()`
  with a positive floor ≤ 315 ETH and `getETHUSDPrice()` positive; the wrapper
  reverts `OracleUnavailable()` or the oracle's stale revert otherwise. At block
  26,721,365 the manual floor (4.29 ETH, set 1796540843) is older than
  `manualFloorMaxAge` (604,800 s), so `getFloorPriceETH()` reverts and the owner
  must call `setManualFloor(<floor in ETH>)` first.
- The verification files were compiled before the oracle check was added; recompile
  `EWBDeedCreditHandshake.sol` (0.8.19, paris, optimizer 200, viaIR) and refresh
  the creation/runtime/ABI/Standard-Json/manifest before deploying.
- `approveDelegation(deployedWrapper, 10000000000)` on the USDC variable debt
  token `0x72E95b8931767C79bA4EeE721354d6E99a61D004`, signed by Ballet. The wrapper
  requires the allowance to equal the tranche exactly in Ballet mode, and the
  borrow consumes it to zero; the existing allowances (Ballet → Ballet 10,000 and
  Ballet → `0x2E4C…2738D` 10,000) name neither the wrapper.
- Ballet's Aave account must hold eligible collateral (any Aave-listed reserve,
  not only WETH): the wrapper requires `collateral != 0`, `available borrows ≥
  draw`, current HF ≥ 2.0 and projected post-draw HF ≥ 2.0 (`collateral ×
  threshold ≥ (debt + draw) × 2`). At block 26,721,306 Ballet reads collateral 0,
  debt 0, HF at maximum, so Aave would revert the borrow until collateral is
  supplied with `onBehalfOf = Ballet`.
- Then Ballet calls
  `bindAndDrawAsBallet((deedHash, evidenceHash, termsHash, lockId, expiry, deadline))`
  (selector `0xc0f7bc13`) on the deployed wrapper. It binds the deed commitments,
  checks the lock, allowance and capacity, borrows 10,000 USDC variable (mode 2)
  on `onBehalfOf = Ballet`, and transfers the USDC to Ballet in the same
  transaction. `cumulativeDrawn` becomes 10,000 and `remainingFacility` 490,000.

No transaction prepared here; financial HOLD stands.
