# EWB ecosystem wrap — 2026-12-24

Read-only ecosystem wrap. Nothing was signed, approved, deployed or broadcast.
Live figures are from block **26,698,754** (2026-12-24 07:30:35 UTC) unless
another block is named. This wrap covers the digital assets actually locked
on-chain, the lending projection, the royalty record (past five years and
forward), the requested voting-right pledge and bankable-instrument hardening.
No legal advice is given; no lawyer, bank, custodian or lender is engaged.

## 1. The market-facing picture in one table

| Role | Address | Verified? | Live state |
| --- | --- | --- | --- |
| Owner / Ballet wallet / SPV treasury | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` | EOA | 1.324975 USDC, 0 WETH, 0.03720452 ETH; Aave collateral 0 |
| EWBWhaleVault (V1) | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` | Sourcify exact | `lockCount` 0, total face 0, `tiersLocked` true |
| EWBWhaleVaultV2 clone | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` | **unverified** | `lockCount` 2, 630 ETH face; lock 2 active on 636/640, no expiry; 0 assets held |
| V2 CreditBridge | `0x4e66693a6331788036E25b39d71e2aE82Be64d58` | Sourcify partial | ETH-only; 0.03 ETH; total deployed 0; LTV 3,000; `fund()` onlyOwner |
| Second delta vault | `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41` | **unverified** | version `1.0.0-coutts`; hedgeAttestor 0; no position; 0 assets |
| Second RevenueRouter | `0x23eC9DA9c912b434243E2f75dC6ed0bfBa0c7Bda` | Sourcify exact | income 0; paused false; SPV treasury = owner wallet; `mintingVault` = `0xCf19…` |
| Second MintingRightsVault | `0xCf193D6cE1925d47436E626b8B6B97486734534E` | **unverified** | 0 credits; 0 borrowed; 0 USDC; Aave collateral 0 |
| Private gateway | `0x44839adEFd73eAB2c0929267D996762107f7E452` | **unverified** | owner/beneficiary owner wallet; delegator `0x0795…` (contract); 1 tx; 0 assets |
| Delegator `0x0795…` | `0x0795B1EC50383C768F2e9B8A1e6CF87B83C9a5A0` | unverified | contract, 5,331 bytes; 0 USDC, 0 WETH, 0 ETH; Aave position 0 |
| Old minting vault | `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D` | Sourcify exact | reads V1 `0x7048…`; 0 credits; Aave collateral 0 |
| Old delta vault | `0x173ee583c3263fBe41ac08B25484E9798102C12D` | Sourcify exact | version `1.0.0-coutts`; hedgeAttestor 0; 0 assets |
| Old bridge | `0xb4145e014A8338531f136FE73ECFed0dd452BA57` | Sourcify exact | `whaleVault` = `0x2E4C…`; 0 ETH; never reached |
| Circle settlement gate | source only | not deployed | no address, no Circle Mint account id |
| EWBPrivatePool | none | none | no contract, no script, no address |

## 2. What is actually locked — digital assets only

- **Locked on-chain today:** token IDs **636 and 640** on the unverified clone
  `0x7B9f…`, lock ID **2**, recorded face **630 ETH**, active, `expiresAt = 0`
  (no expiry), purpose `EWB-V2-Epic-Collateral`. Lock 1 is the same pair and is
  inactive. The collection is `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`;
  owner of both is the owner wallet.
- **Not locked:** the three deed rights **9332, 9246, 8949** are unlocked on
  both vaults (`isMintingRightLocked` false, `tokenIdToLockId` 0), and
  unassigned (tier 0, assigned false). The 652 ETH collective lock is proposed,
  not live.
- **Only digital assets are locked.** The NFTs stay in the owner wallet; the
  vault records a lock, it does not hold the token, the deed, the physical
  artwork, the trademark, the royalty stream or voting rights. The collection
  does not enforce the lock on transfer.
- **Recorded face is not cash.** 630 ETH face is a tier-derived recorded face;
  there is 0 WETH and 0 ETH in the vault, and only 0.03 ETH in the bridge.

## 3. Lending projection from the tier allocation

The supplied allocation calculation is a **theoretical** figure derived from
documented counts and floors — not confirmed collateral and not a balance:

| Tier | Count | Face per token | Face value | LTV | Implied credit |
| --- | ---: | ---: | ---: | ---: | ---: |
| Standard | 7,362 | 1 ETH | 7,362 ETH | 8% | 588.96 ETH |
| Rare | 1,398 | 10 ETH | 13,980 ETH | 15% | 2,097 ETH |
| Super Rare | 466 | 22 ETH | 10,252 ETH | 25% | 2,563 ETH |
| Epic | 93 | 315 ETH | 29,295 ETH | 30% | 8,788.50 ETH |
| **Total** | **9,319** | | **60,889 ETH** | | **14,037.46 ETH** |

- The documented vault credit ceiling is **6,391 ETH**, lower than the
  LTV-weighted 14,037.46 ETH. The ceiling, not the tier arithmetic, is the
  current cap. The counts sum to 9,319, matching `tokenPoolCount()`; no chain
  read returns the split or confirms assignments.
- On the one live lock (630 ETH face, 30% LTV), the nominal calculation is
  **189 ETH**; the bridge holds **0.03 ETH** and has deployed **0**.
- The proposed 652 ETH lock is not live. The 10,000 USDC drawdown to the owner
  is not funded: all EWB accounts read 0 collateral and 0 debt; every tested
  live route reverts on Mainnet state (see `EWB-PRIVATE-POOL-10K-AUDIT-2026-12-24.md`).
- The projection is not a receivable or income; a loan is repayable and bears
  interest.

## 4. Royalties — five years back and forward five years

**Back five years (2022–2026), from the on-chain record:**

- Collection `0x0c06…e3A4` created 2022-01-30 at block 14,110,092, mint price
  0.3 ETH; 96.36 ETH of primary sale revenue paid out in six `withdraw()` calls
  (2022-01-31 to 2022-04-11) to three shareholder addresses under an 82/15/3
  split. That is a revenue split, not a royalty.
- **Royalty received by any EWB address, 2022–2026: 0.00 ETH.** The collection
  implements no royalty standard (`royaltyInfo` absent), no rate and no receiver;
  any 10% is a marketplace setting.
- Second collection (Gorilla in a Pink Mask) primary revenue ≈15.78 ETH; both
  collections ≈112.14 ETH. Lifetime secondary volume recorded ≈4.375 ETH.
- Potential claims, if a grant existed: 9.636 ETH on the 96.36 ETH collection 1
  base at 10%; 11.214 ETH on both collections at 10%; 17.43 ETH on the stated
  174.3 ETH rights valuation. **None is a debt provable on-chain; the grant is
  missing.**
- No `EWBLicenceBridge` and no royalty settlement module is deployed; no
  royalty income has ever been booked on-chain.

**Forward five years (2026–2031):**

- There is no on-chain royalty stream, oracle, receiver or adopted grant to
  project from. Any forward figure is a scenario, not a chain state.
- If a grant is later executed, the only recorded bases are: 10% of qualifying
  receipts (e.g. 96.36 ETH → 9.636 ETH, 112.14 ETH → 11.214 ETH) or 10% of the
  adopted rights valuation (174.3 ETH → 17.43 ETH), and `EWBRoyaltySettlementV3`
  computes on the **marketplace fee received**, not the gross sale.
- Do not add the revenue base and the valuation base; do not call a loan,
  valuation or marketplace setting a receipt. Five-year future royalty is
  **Unavailable** until a signed grant and realized receipts exist.

## 5. Total voting-right pledge

- No voting module, voting balance, voting-rights token or on-chain voting
  record was found in any repository or in the deployed collection. Voting
  rights are an off-chain/trademark-and-IP governance right; they cannot be
  locked, counted or transferred by the current contracts.
- A total voting-right pledge therefore requires a signed off-chain deed or
  security agreement charging the voting rights (alongside the trademark and
  royalty rights) to the lender, and an on-chain record of the document hash.
- Existing `EWBCollectiveLien.sol` pledges **token IDs** and records a 730-day
  lien; it does not mention voting rights, trademarks or royalties. It is source
  only and not deployed.

## 6. No lawyer, no bank: what an on-chain lock can and cannot lend

- **Without counsel:** an on-chain lock can secure only what the contract can
  control and enforce on-chain — the token IDs and the lock record. A trademark
  (e.g. UK registration referenced as UK00003897277 in `EWB-123`) and a royalty
  or voting right are legal rights; without a signed assignment/security
  agreement and perfection, an on-chain contract cannot seize or sell them.
- **Without a bank:** there is no external fiat/USDC funding provider on chain.
  The SPV treasury is the owner wallet with **1.324975 USDC**. Aave has USDC
  liquidity (363,267,861.41 USDC read), but no EWB account has collateral; the
  gateway has no Aave permission (delegator allowance 0, delegator is an
  unidentified contract, delta collateral 0); the second minting vault's
  borrow call reverts on its delegated-allowance check; the old minting vault
  reads the empty V1 lock book.
- The only "bankable instrument" that exists on-chain today is the clone's lock
  record for 636 and 640 (630 ETH recorded face, no expiry). The proposed
  instrument for 9332/9246/8949 (652 ETH, 730 days) is not yet on chain.
- To make an instrument bankable without a lawyer or bank, at minimum: an
  identified lender/funder; a signed security agreement covering the token IDs,
  the deed, the trademark, the royalty and voting rights; an enforceable
  seizure/sale right; a funded collateral account or accepted credit; and a
  verified contract with an owner-controlled but tested enforcement path.

## 7. Hardening status

Already in source/tests (not deployed):

- `EWBAaveDebtLinkedLock.sol` — explicit 365/730-day constructor; reject
  extra Aave approvals/delegation; lock requires funded collateral and a
  delegation; release requires term expiry, unchanged owner, zero Aave debt and
  unchanged collateral; 11 fork tests pass.
- `EWBCreditBridge.sol` (fresh) — LTV, per-lock cap, oracle freshness, repayment,
  default/write-off; Forge suite 175/175 passed on the last reported run.
- `EWBV2BondAdapter.sol` — reads the V2 clone lock 2 (636/640), owner-only
  borrow, 2.0 health floor, direct USDC settlement; unit tests only; not
  deployed.
- `EWBCollectiveLien.sol` — 730-day token-ID lien with debt-gated release and
  default recovery; not deployed and not in the active branch's deployed set.
- Repository verification record [V2-CLONE-LOCK-VERIFICATION.md](freemilk://file?path=EWBWhaleVaultV2/V2-CLONE-LOCK-VERIFICATION.md)
  was added to `EWBWhaleVaultV2` and pushed.

Still unhardened / unresolved:

- Unverified contracts `0x7B9f…` (clone), `0x6EF4…` (delta), `0xCf19…` (minting
  vault) and `0x4483…` (gateway) have no source on either registry.
- Owner is a single EOA on every contract; no timelock/multisig/guardian.
- No external funding provider or Circle Mint account; no hedgeAttestor set on
  either delta vault; no revenue router call path from the minting vault.
- No on-chain collateral anywhere; no legal deed, trademark pledge, voting
  pledge, royalty grant or independent valuation; no lender acceptance.
- GitHub Actions: workflow log for job 159280596992 (`Royalty facility mainnet
  fork`, run 51538235934) returns `BlobNotFound`. This is a GitHub log-storage
  retrieval failure, not a contract revert; the job's original log is
  unavailable and the run must be re-run to see its outcome. Repository checks
  also record GitHub billing failures stopping jobs from starting.

## 8. Next steps, in order

1. Recover source/ABI for `0xCf19…`, `0x6EF4…`, `0x4483…` and the clone; decide
   which deployed graph is authoritative (V1 `0x7048…` vs V2 `0x7B9f…`).
2. Establish actual funding: name the lender/funder, fund USDC, and put
   collateral on the borrowing account; execute the 10,000 USDC drawdown and
   verify it on a fork/eth_call before any signature.
3. Freeze the legal package: deed, trademark assignment, royalty grant and
   total voting-right pledge, all to the same lender; record hashes on chain.
4. Deploy (only after owner approval) the verified hardening already written or
   the chosen existing adapter; do not build another parallel system.
5. For the 652 ETH proposal, assign tiers on the chosen vault, lock 9332/9246/
   8949 in one lock with a 730-day expiry, and verify the lock record; no
   transfer or spending-power release before the above.


## 9. Strictly on-chain money / 1,000,000 USDC drawdown readiness / institutional lock-up

### 9.1 The on-chain money rails that exist vs the stated income

The verified `EWBRevenueRouter` (`0x23ec…` for the second stack; `0xC810…` for
the first) names five income streams in its source:

| Stream | Named source | Live state |
| --- | --- | --- |
| 0 — LP fees | Uniswap V3 EWB/WETH position | No on-chain income recorded; router `getIncomeHistoryCount` 0 |
| 1 — stETH yield | Aave long leg | Delta vault Aave position 0, `totalDeployed` 0 |
| 2 — dYdX funding | Off-chain dYdX account, attested | `hedgeAttestor` 0; no attestation ever submitted |
| 3 — private pool interest | Private pool | **No EWBPrivatePool contract/deployment exists** |
| 4 — minting vault interest | Minting vault `sweepInterestToRouter` | Router names `0xCf19…` as minting vault, but no call has ever been made; the minting vault has 0 USDC and no router call in its bytecode path |

`getTotalIncome()` on the second router = `(0, 0, 0, 0)`; history length 0;
USDC balance 0. The first router also holds 0 USDC. There is therefore no
streaming income on chain today; the five streams are a design and an
accounting surface, not realised inflow.

Strictly on-chain money movement that can happen today is only USDC already
held by an address that has approved a spender. The SPV/owner wallet holds
**1.324975 USDC**; all EWB contracts hold 0 USDC. Aave has liquidity
(363,267,861.41 USDC read) but will not lend it to any EWB account until
collateral is on the borrowing account.

### 9.2 1,000,000 USDC drawdown readiness

"Drawdown ready 1m" is a **target, not a live result**:

- 10,000 USDC already fails every live route on unmodified Mainnet state
  (old vault `TokenNotLocked(636)`; second vault `Exceeds delegated Aave
  allowance`; gateway `ONLY_DELEGATOR`/`UNAUTHORIZED_BORROWER`; direct Aave
  `LtvValidationFailed()`).
- 1,000,000 USDC requires collateral on the borrowing Aave account. At the
  recorded Aave WETH LTV of 8,100 bps, a 1,000,000 USDC borrow needs roughly
  1,234,568 USD of WETH collateral (about 797 WETH at the current ~1,549 USD
  reference used here); at the project's 1.5 health floor it needs about
  1,785,714 USD (about 1,153 WETH). These are arithmetic projections, not
  balances. No EWB account holds WETH or any other Aave collateral.
- No lender/funding provider is configured; no Circle Mint account is
  configured; no external USDC has been received.
- A 1M drawdown is therefore **not ready** until: the borrower account is
  funded with collateral; the delegation/allowed-account issue is resolved;
  the lender is named; and a Mainnet-fork simulation succeeds.

### 9.3 Mainnet-fork status

- The repository has fork suites for the Aave debt-linked lock (11/11 pass in
  the last recorded run), the fresh lock/escrow route, and the broader Forge
  suite (175/175 passed on the recorded commit).
- The live-contract draw paths above were simulated against block 26,698,754;
  no fork test can make an unmodified live route succeed where its call
  reverts on chain.
- The GitHub Actions run for `Royalty facility mainnet fork`, job
  159280596992 / run 51538235934, cannot be read: GitHub returned
  `NOT_FOUND` / `BlobNotFound` for the log blob. That is a log-storage error,
  not a Solidity revert; the job's execution outcome is unavailable from that
  log. Other repository checks are blocked before start by GitHub billing
  failures. A re-run is required to obtain a new log.

### 9.4 Institutional lock-up — the hard standard

An institution-grade lock-up should mean all of the following, on chain and in
the security package, with no reliance on informal statements:

1. **Enforceable collateral:** the token IDs are either held in a contract that
   can refuse transfer or subject to a recorded lien that survives transfer;
   the current collection does not enforce the vault lock on transfer.
2. **Fixed term and release gate:** 730-day term; release only after expiry and
   zero debt; no admin bypass; no revaluation below the financed requirement.
3. **Lender control on default:** a named lender with on-chain right to seize
   or instruct sale, capped at the outstanding obligation plus agreed costs.
4. **Hardened, verified contracts:** source verified on Etherscan/Sourcify;
   the unverified clone, delta vault, minting vault and gateway are not
   institution-grade until verified or replaced.
5. **Real funding and settlement:** a named funder and a funded USDC facility;
   USDC paid to the owner wallet in the same call, with repayment accounting.
6. **Legal annex (no lawyer means no enforceability for the off-chain rights):**
   the deed, trademark (`UK00003897277` as referenced), royalty receivables and
   total voting rights must be assigned/charged in a signed security agreement.
   Without it, only the on-chain token record is locked; the trademark and
   voting/royalty rights remain unsecured and cannot be sold by a contract.
7. **No "corporate fluff":** each figure is either a live chain read, a signed
   legal document, or labelled a projection. The 630 ETH face is a recorded
   value, not cash; the 60,889 ETH tier face and 14,037.46 ETH LTV figure are
   theoretical; the 6,391 ETH ceiling is a parameter, not available liquidity;
   the 630/652 ETH face is not a receivable; the 1.324975 USDC is the only
   spendable treasury balance today.

### 9.5 "We are the bank / a provider of electricity" — how to leverage that

Treat EWB as an on-chain utility that turns a productive right (minting
rights, deeds, IP, royalties, voting control) into a financed instrument. The
lever is not a new token or a duplicate contract; it is the existing evidenced
assets plus three links that are currently missing:

- **Collateral link:** lock the digital right and put real collateral on the
  borrow account; minting-right face alone is not Aave collateral.
- **Income link:** route actual realised receipts from the named streams into
  the facility; today all five streams read 0.
- **Enforcement link:** a signed security agreement and a lender who can
  enforce against the deed/trademark/royalty/voting rights as well as the
  token.

Until those three links exist, "we are the bank / provider of electricity" is
a positioning statement, not a balance-sheet fact. The leverage to pursue is
1M USDC drawdown readiness once the collateral and funding are real, not
another layer of contracts.

### 9.6 Hard operating rules (no more soft commitments)

- No draw, release, signature or broadcast without the owner's explicit go.
- No claim of "collateral" for a face value; no claim of "income" for a
  royalty, valuation or loan; no claim of "verified" for an unverified address.
- No mixing of stated claims (60,889 ETH, 14,037.46 ETH, 174.3 ETH, $25m art,
  "Hard Scan owns the rights") with chain reads.
- No new system while `EWBPrivatePool` is absent, the gateway/vault pointers
  are mismatched, and the live routes revert.
- Fix in this order: source/unverified contracts → funding and collateral →
  legal pledge package → verified deployment/fork proof → 1M drawdown.


## 10. Trademark, 1% strategy, Whale lock-and-lend

### UK trademark (owner-supplied record)

- Mark: Gorilla in a Pink Mask
- UK trademark number: **UK00003897277**
- Filed: **5 April 2023**
- Registered: **30 June 2023**
- This is an off-chain IP right. No repository contract or Mainnet address
  records it, and no on-chain pledge over it exists. To make it part of an
  enforceable collateral package, the security agreement must charge
  UK00003897277 expressly (with the deed/royalty/voting rights) and record the
  document hash; the chain lock alone does not pledge a trademark. The
  registration date is after the 2022 collection mint and the 2022–2026
  royalty period described above; it does not by itself create a royalty
  receipt.

### 1% strategy

- Recorded here as the owner's directive: **1% strategy**. No 1% rate or fee
  exists in the deployed EWB contracts, the verified router source, or the
  current repository contracts. The verified marketplace royalty reference is
  10% of the marketplace fee (and 10% is a marketplace setting, not a code
  constant); the router streams and tier LTVs are different parameters.
- Therefore 1% is a policy term to be defined in the facility/security
  agreement (its base, payee, term and whether it is a fee on drawn amount,
  face, income or sale), not an on-chain fact. It must not be shown as income,
  yield or a balance until a contract or signed document sets it.

### Whale lock-and-lend — the core product

"Whale lock and lend" is the right frame for the existing architecture:

1. **Whale lock:** `EWBWhaleVaultV2` (clone `0x7B9f…`) records the lock.
   Live: lock 2, tokens **636 and 640**, face **630 ETH**, active, no expiry;
   the owner wallet holds both NFTs. The proposed collective lock of 9332,
   9246 and 8949 in one lock (652 ETH, 730 days) is not live yet.
2. **Whale bridge:** `0x4e66…` is the ETH-only V2 `EWBCreditBridge`
   (3,000 bps LTV, 0.03 ETH, total deployed 0); its `onLock` callback called
   `0x6EF4…` `deployLongLeg` with 0.01 ETH in the one live lock transaction.
3. **Lend:** the lending leg is split and not working yet:
   - old `0x2E4C…` reads V1 `0x7048…` (zero locks), so borrow reverts
     `TokenNotLocked(636)`;
   - second `0xCf19…` reads the V2 clone but reverts
     `Exceeds delegated Aave allowance`;
   - `EWBV2BondAdapter` is the only source written for V2 lock 2 but is not
     deployed (mock tests only);
   - `EWBLendPool` is WETH, undeployed, and hardcodes old delegator `0x2E4C…`;
   - no account holds Aave collateral, and no external USDC lender/funder is
     named.
4. **Whale standard:** live read > signed document > labelled projection.
   630 ETH face is a recorded value, not cash; 0.03 ETH is the only ETH in the
   bridge; 1.324975 USDC is the only USDC in the SPV wallet; the Aave pool's
   363,267,861.41 USDC is available market liquidity, not EWB's.
5. **Next action for Whale lock-and-lend:** fund the borrow account and name
   the lender, resolve the second vault's delegation check, deploy the chosen
   verified adapter (only after owner approval), then prove the 1M USDC
   drawdown on a Mainnet fork before signing any transaction.


## 11. Final directives added to the wrap

- **Whole-system pledge replaces per-token locks.** The target instrument is
  one pledge over the whole ecosystem, owner wallet as lender/pledgee/collector
  and SPV; no individual-token lock, no wealth-management wrapper, no Ltd/SPV
  company. See `WHOLE-SYSTEM-PLEDGE.md`.
- **No more fixing individual smart contracts.** The old minting vault,
  second minting vault, delta vault, gateway and clone stay as legacy records;
  do not keep patching them individually.
- **Hard Scan appraisal and full deed rights** are part of the pledged package,
  as stated by the owner; they are off-chain annex items (document hash), not
  chain reads.
- **Coutts-standard lock-up, 1% strategy, leverage loop and ring-fence:**
  730-day system lock, debt-gated release, single system ring-fence, loop
  accounting for draw → repay → restore capacity; "1.0.0-coutts" is a source
  version string, not a bank relationship. The 1% term is an owner policy to
  be defined in the facility document, not a code constant.
- **No pricing exercise:** use the established ownership and Hard Scan
  appraisal; label 60,889 ETH face, 14,037.46 ETH LTV credit and 630/652 ETH
  figures as projections/recorded face, never as cash or confirmed Aave
  collateral.
- **Key-ready:** only the owner wallet signs and collects; no new deployment,
  no broadcast and no draw until explicit owner approval; 1M USDC drawdown
  remains a target, not a live result.


## 12. One loan total — private credit line, no high-street lender

- **One aggregate loan total:** all advances to all borrowers are recorded under
  one system loan total and one private credit line (`totalPrincipal`,
  `totalCollected`, `totalOutstanding`); no per-token or per-borrower lock is
  the instrument.
- **Backed by the whole on-chain stack:** the pledge covers the complete
  ecosystem (digital rights, locks, deeds, Hard Scan appraisal/full deed rights,
  trademark UK00003897277, royalty and voting rights and streams, contract
  positions and proceeds), recorded as one system ring-fence.
- **Private credit only:** no high-street lender or bank is assumed or
  engaged. The line is owner-controlled private credit backed by the stack;
  the owner wallet is lender, pledgee and collector.
- **Ready status:** the key/signature specification is ready; the line is not
  funded. Live cash remains 1.324975 USDC in the owner wallet; all EWB accounts
  hold 0 USDC, 0 WETH and 0 Aave collateral. "Ready" is not a claim that a
  1M USDC draw has succeeded.
- **Next action:** owner approval → sign legal annex and record hashes → name
  the private funder/fund the line → put collateral on the borrowing account →
  Mainnet-fork proof of the draw → only then sign/broadcast.


## 13. Oracles, fork, API and Whale lender OTC

- **Oracles:** the live verified oracle is `0x5A82A37899219f58cBd21D7F1873554eb5A21bEe`;
  its recorded manual floor is 4.29 ETH, its `ewbPool()` is
  `0x0000000000000000000000000000000000000000` and the earlier audit records
  the manual floor as stale. The fresh oracle `EWBFloorOracleFresh` at the
  predicted `0xFa12…22D6` has 0 bytes of code (not deployed). No on-chain oracle
  prices the trademark, deeds, Hard Scan appraisal, royalty stream or voting
  rights. The "no pricing exercise" rule means the pledge itself needs no new
  price oracle; any Aave draw uses Aave's own WETH oracle.
- **Mainnet fork:** fork suites exist; the hardened Aave debt-linked lock
  passed 11/11 and the broader suite passed 175/175 on the last recorded runs.
  No fork currently proves a 1,000,000 USDC draw from the live stack because
  no borrowing account is collateralised and no funding provider exists. The
  GitHub Actions log for job 159280596992 (`Royalty facility mainnet fork`,
  run 51538235934) is unavailable (`BlobNotFound`), so its execution result
  cannot be read; a re-run is needed. Other repository jobs are blocked at
  start by GitHub billing failures.
- **API / OTC connection:** no Whale lender API, OTC endpoint, API key,
  webhook or settlement URL exists in the repositories. The gateway
  `0x4483…` is unverified and has never lent; `CircleMintSettlementGate` and
  `SettlementGatewayAdapter` are undeployed prototypes; no high-street lender
  is used. To connect a private Whale lender OTC the following must be named
  and recorded: the lender entity/address, the signed credit terms, its USDC
  funding address, the settlement confirmation method (on-chain transfer or
  attested gateway reference), its oracle/price source, and an API endpoint
  and key held outside the repository. None is configured today, so no API
  connection can be claimed.
- **What is key-ready now:** only the owner-wallet signing/pledge specification
  (`WHOLE-SYSTEM-PLEDGE.md`); the lender/API connection, funding and 1M draw
  remain owner decisions and are not on chain.


## 14. Leverage — the only numbers that matter

- **Theoretical tier leverage:** 60,889 ETH face at the tier LTVs gives
  **14,037.46 ETH** implied credit; the vault ceiling is **6,391 ETH**, so the
  ceiling caps it. This is arithmetic on stated counts/floors, not funded
  capacity.
- **Live leverage:** the one clone lock is 630 ETH face at 3,000 bps = **189 ETH**
  nominal; the V2 bridge holds **0.03 ETH** and has deployed **0**. The owner
  wallet holds 0 WETH and every Aave account holds 0 collateral and 0 debt.
- **1M USDC leverage:** at Aave's WETH LTV 8,100 bps, 1,000,000 USDC needs
  roughly 1,234,568 USD of WETH collateral (≈797 WETH at the ~1,549 USD
  reference); at the project's 1.5 health floor, ≈1,785,714 USD (≈1,153 WETH).
  These are projections, not balances.
- **Loop:** lock whole ecosystem → ring-fence → draw USDC → collect repayment
  to owner wallet → restore capacity → repeat. One aggregate loan total, one
  private credit line, no per-token lock, no high-street lender.
- **Leverage rule:** no rehypothecation, no second pledge on the same
  ecosystem, no loan booked as income, and no draw counted until USDC is
  actually in the owner wallet.


## 15. Proposed 500,000 USDC full-ecosystem wrapped lending facility

Status: **proposed specification only** — not legally established, not funded,
not deployed, not fork-proven. PR #36 (`docs/EWB-500K-ROYALTY-UNDERWRITING.md`,
head `27d866e`) covers the narrower royalty-backed underwriting; this broader
collective-security structure is separate and has not yet been legally
established, pushed as an executed structure or funded.

### 15.1 One ecosystem, one facility, one repayment waterfall

The 500,000 USDC facility uses the whole eligible EWB ecosystem as the private
underwriting package instead of individual NFT locks. The package is:

| Package item | Stated status | Chain evidence / gap |
| --- | --- | --- |
| Trademark UK00003897277 | Filed 5 Apr 2023, registered 30 Jun 2023 | Off-chain; no on-chain pledge |
| Physical artwork | Ownership and valuation stated by owner | No title/deed or custody on chain; appraisal is off-chain |
| Minting rights | Eligible rights, tokens and allocation | Live lock on clone 0x7B9f: 636/640, 630 ETH face; 9332/9246/8949 unlocked |
| Royalties | 10% revenue stream proposed | 0.00 ETH received 2022–2026; no grant; 10% is a marketplace setting |
| Collective security and royalty pledge | Proposed | No signed agreement; no on-chain system pledge |
| Term | 730-day proposed term | Clone lock 2 has no expiry; collective 730-day lock not live |
| Private lender underwriting | Proposed | No named private lender; no high-street bank claimed |
| WETH-funded Aave position | Needed for Aave draw | Every EWB/owner Aave account reads 0 collateral, 0 debt |
| EWB Credit Gateway | Existing 0x4483…E452 | Unverified; 0 borrow allowance; 0 collateral; simulation reverts |
| 500,000 USDC | Proposed facility | Not funded; SPV/owner wallet holds 1.324975 USDC |
| Settlement to Ballet wallet | Owner wallet 0xc82A…46cf | Direct destination is valid; no live route succeeds |

### 15.2 Existing infrastructure — role and live gap

| Contract | Role in the proposal | Live status |
| --- | --- | --- |
| EWBGorillaOracle `0x5A82…1bEe` | Valuation reference | Verified; recorded manual floor 4.29 ETH is stale; ewbPool 0; fresh oracle not deployed |
| EWBWhaleVault `0x7048…07529` | Eligible rights records | Verified; lockCount 0; tiersLocked true; V1 |
| EWBWhaleVaultV2 clone `0x7B9f…9A08` | Rights lock book | Unverified; 2 locks / 630 ETH face on 636/640 |
| EWBMintingRightsVault `0x2E4C…2738D` | Minting-rights facility (old) | Verified; reads V1, 0 locks; Aave collateral 0; borrow reverts TokenNotLocked(636) |
| Second minting vault `0xCf19…534E` | Minting-rights facility (new) | Unverified; points clone; borrow reverts Exceeds delegated Aave allowance |
| EWBRevenueRouter `0xC810…8c80` / `0x23ec…7Bda` | Royalty/income collection | Verified; both hold 0 USDC; total income 0; history 0 |
| Coutts-labelled DeltaVault `0x6EF4…9D41` | Collateral strategy | Unverified; version `1.0.0-coutts`; hedgeAttestor 0; no position |
| EWBStackDelegator | Authorised execution | **No such contract, address, script or source found in the repositories**; role undefined |
| EWB Credit Gateway `0x4483…E452` | USDC payout | Unverified; owner/beneficiary owner wallet; delegator `0x0795…`; allowance 0; no draw succeeds |

### 15.3 Double-counting guardrail

The facility must avoid counting overlapping artwork, trademark and
minting-rights valuations more than once:

- The artwork appraisal ($10m–$25m range, owner-stated/photo appraisal),
  the 60,889 ETH tier face, the 630/652 ETH lock face, the 174.3 ETH rights
  valuation and the 10% royalty claim are different bases, not additive.
- The 60,889 ETH tier face is a projection from documented counts/floors;
  the vault ceiling is 6,391 ETH; the 630 ETH live face is a recorded value;
  none is cash or Aave collateral.
- A 500,000 USDC facility needs actual eligible Aave collateral and a real
  lender/funder; it cannot be borrowed against the same value counted twice.
- One ecosystem, one facility, one aggregate loan total, one repayment
  waterfall: repayment/income flows to the owner wallet; no second pledge on
  the same ecosystem; no per-token lock as the instrument.

### 15.4 What is needed before the 500k facility can be called real

1. Signed collective security and royalty pledge over the trademark, the
   artwork/deed, the minting rights, the royalty stream and voting rights, plus
   Hard Scan appraisal/full deed rights; record document hashes on chain.
2. Resolve double-counting in the asset schedule: one recognised value per
   asset; no stacking of the tier face, appraisal, valuation and royalty base.
3. Name the private lender/funder and fund the 500,000 USDC line (no
   high-street lender assumed).
4. Establish actual Aave-eligible collateral on the borrowing account and
   resolve the gateway/delegation/stack-delegator role.
5. Prove the full 500,000 USDC draw and repayment waterfall on a Mainnet fork
   before any signature.
6. Until then: 0 funded, 0 borrowed, 0 collateral; the facility is a proposal.

### 15.5 GitHub log status

The latest retrieval attempt for the `Royalty facility mainnet fork` workflow
returned `NOT_FOUND` / GitHub API 404 / `BlobNotFound` for all three jobs:
Solidity compilation `159299392152`, Mainnet fork baseline `159299391601`,
Execution acceptance `159299457582`. This is a GitHub temporary-log-link /
blob retrieval error, not a confirmed Solidity or Aave error. The underlying
build failure remains unidentified; a re-run is needed; no contract changes
were made during the check.


## 16. Execution environment and the corrected fork command

Verified read-only on 2026-12-24:

- **Cloudflare RPC `https://cloudflare-eth.com`:** reachable; `eth_chainId` = `0x1`;
  latest block **26,699,111**; block headers readable back to block 25,465,892.
  **Historical state is not available:** at block **26,685,509** `eth_getCode`
  for the clone `0x7B9f…` returned `0x` (empty), `lockCount()` returned empty
  and the bridge balance returned 0, while live the clone has code and
  `lockCount()` 2. Cloudflare is therefore a latest-state RPC, not a valid
  archive endpoint for a historical `forge --fork-url` pin.
- **`EWBV2BondAdapterTest` is a mock unit test, not a Mainnet fork test.**
  `setUp` uses `vm.etch` to replace the Aave Pool, USDC, WETH, debt token,
  collection and clone addresses with mock contracts; it never calls
  `vm.createSelectFork`. Running it with `--fork-url` forks a chain and then
  overwrites the relevant contracts with mocks; passing proves adapter logic
  against mocks, not live Mainnet state or a 10,000 / 1,000,000 USDC draw.
- **Corrected commands:**
  - mock unit test: `forge test --match-contract EWBV2BondAdapterTest -vvvv`
  - Cloudflare latest check: `cast block-number --rpc-url https://cloudflare-eth.com`
  - a real fork proof needs an archive RPC and a test that reads real chain
    state (or deploys the adapter on the fork), with a pinned block.
- **Environment status:** Foundry is not installed in this execution
  environment; GitHub repository connection failed on DNS; Cloudflare RPC also
  failed on DNS there; the Mainnet fork simulation and USDC drawdown were not
  executed. This is an environment block, not a confirmed contract failure.
- **GitHub Actions logs:** the `Royalty facility mainnet fork` jobs
  `159299392152`, `159299391601` and `159299457582` returned GitHub API 404
  `BlobNotFound`; the underlying build failure remains unidentified, and the
  repository's other checks are blocked at start by GitHub billing failures.
- No transaction was signed or broadcast during these checks.
