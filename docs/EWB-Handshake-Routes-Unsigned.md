# Handshake routes — unsigned payloads (HOLD)

Status: unsigned. Nothing signed, deployed or broadcast. Financial HOLD active.
Live reads at block 26,749,902 (nonce, balances, oracle) and 26,749,940 (lock
simulation) on Ethereum Mainnet, chain 1.

Two handshake routes are prepared as JSON, both with Ballet as provider, debtor
and sole beneficiary:

| Route | Source | Facility | Payload |
| --- | --- | --- | --- |
| Packaged USDC handshake (requested) | `deed-credit-handshake/contracts/EWBDeedCreditHandshake.sol` | 20,000 USDC non-revolving, 10,000 USDC first draw | `deploy/handshake-usdc-unsigned-txs.json` |
| Current WETH handshake (backup) | `contracts/EWBDeedCreditHandshake.sol` | 20 WETH, single 20 WETH draw | `deploy/handshake-weth-unsigned-txs.json` |

Both are built by `scripts/build-handshake-payloads.mjs`. The packaged sources
are compiled fresh by `scripts/build-handshake-artifacts.py` in an isolated
Foundry project (solc 0.8.19, optimizer 200, viaIR, Paris) into
`deploy/creation-bytecode/`, `deploy/runtime-bytecode/` and the record
`deploy/handshake-artifacts.json`: the older hex under
`deed-credit-handshake/verification/` predates the 20,000 USDC cap and the
oracle requirement. The WETH handshake bytecode comes from the main project
build.

## 1. Packaged USDC handshake (requested route)

Sequence from Ballet nonce 715 (live pending nonce 715):

1. `CREATE EWBDeedCreditHandshake(provider_=Ballet, whaleHash_=WhaleVault V1
   codehash 0x707a799d…0e27, nftHash_=collection codehash 0xacb48009…fae0)` —
   predicted wrapper `CREATE` address is in the payload.
2. USDC variable debt token `0x72E9…D004`: `approveDelegation(wrapper,
   10000000000)` — exact 10,000 USDC; Ballet mode requires the allowance to
   equal the tranche and consumes it to zero.
3. Wrapper: `bindAndDrawAsBallet((deed, evidence, terms, 1, expiry, deadline))`
   (selector `0xc0f7bc13`) — binds the deed, accepts as Ballet, borrows
   10,000 USDC variable mode 2 on behalf of Ballet and forwards the USDC to
   Ballet atomically.

The three document hashes, `expiry` (default 2027-01-01 + 790 days) and
`deadline` (default 2027-01-01 + 30 days) are placeholders; the EIP-712
domain separator and agreement digest for the placeholders are in the payload.

The wrapper's own constructor checks pass on live state at block 26,750,078:
WhaleVault V1 codehash `0x707a799d…0e27` and collection codehash
`0xacb48009…fae0` (`eth_getProof` codeHash), V1 owner Ballet and not paused
(block 26,749,902), USDC variable debt token `POOL()` = Aave Pool and
`UNDERLYING_ASSET_ADDRESS()` = USDC. `CREATE` from Ballet nonce 715 predicts
`0xcdb004ae6b70cd45bbb646750502ef659aa79c7f`, the same address the deed stack
predicts for its implementation at nonce 715 — the routes are alternatives.

**Blockers (live):**

- The source hardcodes `WHALE = 0x7048…07529` (WhaleVault V1). V1 cannot take
  rights 761/871: `lockCount()` 0, `tokenTiers(761)` and `(871)` read
  `(0, false)`, `tiersLocked()` true. Simulated from Ballet at block 26,749,940:
  `setTokenTiers([761,871],[0,0])` reverts `"Tiers permanently locked"`;
  `lockMintingRights([761,871], purpose, expiry)` reverts `TierNotAssigned(761)`
  (`0x7acb76dc`, argument 761). Its `_security()` gate therefore cannot pass
  until a lock record over 761/871 exists on the vault it reads.
- EWBGorillaOracle `getFloorPriceETH()` answered 4.29 ETH and `getETHUSDPrice()`
  positive at block 26,749,902 (fresh within `manualFloorMaxAge` 604,800 s);
  both must still be fresh when the bind is sent.
- Ballet Aave account: collateral 0, debt 0, HF max, USDC balance 1.324975,
  native ETH ~0.0194. The wrapper supplies no collateral; a 10,000 USDC draw at
  HF >= 2.0 needs about 14.52 WETH at $1,639.89 WETH and 84% liquidation
  threshold.
- The existing Ballet → Ballet 10,000 USDC delegation does not name the wrapper.

## 2. WETH handshake (backup)

Chained onto the 15-step deed-only stack from `deploy/deed-only-unsigned-txs.json`
(Ballet nonces 715–729), then:

16. `CREATE EWBDeedCreditHandshake(provider_=Ballet, authority_=predicted
    0xA4a8080A…fd85, whaleHash_=codehash of the predicted EWBUnmintedRightsVault
    runtime with its oracle immutable filled, nftHash_=0xacb48009…fae0)` at
    nonce 730.
17. `authority.setRecorder(handshake)` (nonce 731).
18. WETH variable debt token `0xeA51…0fFE`: `approveDelegation(handshake,
    20 WETH)` (nonce 732), exact allowance required in Ballet mode.
19. `bindAndDrawAsBallet((deed, evidence, terms, 1, expiry, deadline))`
    (nonce 733).

Collateral is supplied before step 19 by a WETH holder on behalf of Ballet:
`approve(Pool)`, `supply(WETH, collateral, Ballet, 0)`, `setUserEMode(0)`. Both
collateral and debt are WETH, so HF is price-independent: 20 WETH debt at 84%
liquidation threshold needs at least 47.6190 WETH collateral for exactly HF 2.0.

**Blockers (live):**

- The authority and vault are not deployed: steps 1–15 deploy and bind them.
- Ballet holds 0 WETH; a WETH holder must supply the collateral.

## What is enforced on chain

- **Deed stays locked until repaid.** The handshake is the authority's recorder
  and answers `outstandingByLock(lockId)` with the provider's WETH debt.
  `EWBMintingRightsAuthority.release()` requires `debtWeth() == 0` and a readable
  zero from that getter, and `EWBUnmintedRightsVault.unlockDeedRights` requires
  the authority released: the deed cannot be unlocked while the loan is open.
- **Underwritten against the deed.** `_credit` reads the authority's recorded
  stated deed value (`lockState`) and refuses a draw above `DEED_LTV_BPS` 5000
  of it — 315 ETH on the 630 ETH face — failing closed on a zero value.
- **Health factor and delegation** are checked before and after the borrow in
  `_borrowAndForward`, and the exact tranche allowance is consumed to zero.
- **The packaged USDC route is not enforced lending on V1.** WhaleVault V1
  `unlockMintingRights` is owner-only with no debt check, the handshake keeps
  no remaining balance read, and neither handshake has a default or seizure
  function. Liquidation stays the EWBCreditBridge (default/write-off with the
  lifecycle vault hooks) or the ERC-6551 account lien route; the unminted-rights
  accounts (`EWBUnmintedDeedAccount`) carry validation roles only, no lien.

## Verification inputs

- `deploy/handshake-artifacts.json` — compiler settings, creation and
  runtime-template sizes and sha256 for `EWBDeedCreditHandshakeUsdc`,
  `EWBRouteOneFundingWrapper` and `EWBHandshakeWeth`.
- `deploy/creation-bytecode/*.hex` and `deploy/runtime-bytecode/*.hex` — the
  hex files the payloads are built from.
- The Route One funding wrapper
  (`deed-credit-handshake/contracts/EWBRouteOneFundingWrapper.sol`) is compiled
  here too, but its transaction route is not part of these payloads.
- Artifacts were regenerated from the enforcement change: `EWBUnmintedRightsVault`
  creation 5444 B `e371220f…79a5`, runtime 5231 B `ec07a901…3fce`, and the WETH
  handshake bytecode now carries `outstandingByLock` and the deed underwriting
  gate; the USDC packaged handshake bytecode is unchanged by that change.
