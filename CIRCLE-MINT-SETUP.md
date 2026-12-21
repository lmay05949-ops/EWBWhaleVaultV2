# Circle Mint backing layer — setup, adapter spec and fork proof

Read-only design and specification. Nothing here is compiled, deployed, signed,
broadcast or funded; no Circle funds are claimed. Anything not read is
`Unavailable`, never 0. Signing route: Etherscan sign only (hellonode.net is
stale). Aave stays out: E-Mode 0, section-6c cap `855162000` (855.162 USDC) to
`0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`, `EWBCreditBridge` and
AAVE / CRO / PERP / L1T / L2T / L3T untouched.

Designated settlement and beneficiary address: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
(the owner wallet; the same constant `OWNER` in every contract here).
UK IP holder reference, as stated by the owner: `UK00003897277` — stated, not
read; it is not a chain fact.

---

## A. Circle Mint account and rails — off-chain checklist

Circle Mint issuance and redemption happen in Circle's API and fiat rails. No
Solidity contract can mint USDC: any page or doc here says "Circle" only when
the USDC was actually received on-chain from Circle, read at a block.

### A1. Entity and onboarding (what Circle asks for)

| Item | What to supply | Status |
| --- | --- | --- |
| Legal entity | The entity that will hold the Circle Mint account and be the contracting party: sole proprietor or company, registered name, registered address, trading name | **To confirm with Circle** |
| IP reference | `UK00003897277` (the UK IP holder, as the owner states) | **Stated** |
| Founder / beneficial-owner ID | Passport or driving licence for each beneficial owner and each authorised signatory, plus proof of address | **To supply** |
| Company documents | Certificate of incorporation (or, for a sole proprietor, a trading record); articles; a board resolution naming the account opener and signatories | **To supply** |
| Tax | Tax identification number of the entity | **To supply** |
| Purpose and volumes | A short business description, the expected monthly issuance and redemption volume, the currencies used (USD) and the countries served | **To write** |
| Screening | Sanctions screening of the entity, the owners and the settlement bank details | **Circle's step** |
| Authorised signatories | Named signatories with e-mail and phone for the second factor | **To name** |

### A2. Rails

| Rail | What it needs | Status |
| --- | --- | --- |
| Fiat bank rail (USD) | A bank account in the entity's name; a wire/SWIFT reference; the account is the source for minting and the destination for redemption | **To open** |
| USDC settlement address | `0xc82A…46cf` on Ethereum Mainnet (`chainId` 1). Every mint is delivered to and every redemption is taken from this address | **Stated as the settlement address** |
| Wallet custody | The Ballet cold wallet holds the key; the signing rule is Etherscan sign only, nonce 685 at block 26677711 | **Read** |
| Address proof | Circle will ask for a message signed by the settlement address proving control of it (Ballet's own signing, or an EIP-712 message). No such signature exists yet | **To produce** |
| Chain choice | Ethereum Mainnet only (chainId 1); no other chain is configured | **Decision** |
| Fees and minimums | Circle Mint's issuance and redemption fees and minimums, read from the Circle Mint account terms once the account is open | **Unavailable** |

### A3. API keys, roles and webhooks

| Item | What it is for | Permission |
| --- | --- | --- |
| API key (read) | Read balances, transactions and the account | read-only |
| API key (write) | Create a mint request (USD in → USDC out) and a redemption request (USDC in → USD out) | write; created last, kept in the app's key store and never in a file |
| IP allowlist | Restrict the write key to the origin that requests minting | to confirm |
| Webhook endpoint | Receives the mint and redemption notifications; the endpoint must verify Circle's signature | to configure |
| Webhook events | Issuance completed / failed; redemption completed / failed; address confirmation | to confirm the exact names in the account |

### A4. The separation that must not be blurred

- **Issuance is a fiat act:** the entity pays USD from its bank account, and
  Circle mints USDC to `0xc82A…46cf` on its own schedule. No contract here
  makes that happen and none can.
- **Redemption is a fiat act:** USDC is sent to Circle's settlement address and
  Circle pays USD out; the burn, if driven by Circle, is Circle's transaction on
  Circle's side.
- **On-chain, we only read:** the settlement address's USDC balance, the
  transfer logs that carry USDC to or from it, and the adapter's own attestation
  record. Nothing in this repository presents an API mint as a Solidity call.
- **No Circle funding is claimed:** the only USDC read at `0xc82A…46cf` is
  1,324,975 base units (1.324975 USDC) at block 26677719. Until a transfer from
  Circle is read, the ledger does not say Circle funded anything.

### A5. The five categories the ledger must keep apart

| Category | Where it is read | Claim rule |
| --- | --- | --- |
| Held by Circle (the entity's Circle Mint balance) | Circle Mint API | not a chain read; label "stated by Circle API" |
| Received by the project | USDC `Transfer` logs to `0xc82A…46cf` from Circle's issuance address | only with block, tx hash and amount |
| Allocated to borrowers | `EWBCreditBridge` loans (USDC out of the funding address) | read from the bridge, never inferred |
| Outstanding debt | `EWBCreditBridge.outstandingDebt(lockId)` | read; `Unavailable` on a failed read, never 0 |
| Repaid | `EWBCreditBridge` repayment events | read |

---

## B. Isolated on-chain adapter / gate — `CircleMintSettlementGate`

**Spec only.** It is a proposed contract `contracts/CircleMintSettlementGate.sol`
in `EWBWhaleVaultV2`, not written or compiled yet. It must be the only place
where Circle settlement is modelled, and it must be read-only.

### B1. Hard boundaries

- Immutable, non-proxy: every address, the circle settlement address and the
  window are **constructor arguments stored as `immutable`**; no delegatecall,
  no selfdestruct, no upgrade, no setter, no owner transfer, no third-party
  beneficiary.
- It does **not** touch `AtomicErc6551Token.sol`, `SelectiveLayerPull.sol`,
  `EWBCreditBridge.sol`, the vault, the collection or the ERC-6551 registry. It
  creates no ERC-6551 account and moves no USDC, no WETH and no NFT.
- It is not an ERC-20, not a vault, not a bridge; `USDC` allowance is only
  **read**.
- The lock-confirmation-before-ERC-6551-creation order stays: the gate cannot
  confirm a lock earlier than `SelectiveLayerPull.lockConfirmed(lockId)` does.

### B2. The record (owner-written, on-chain, this gate only)

The one write the adapter may own is its own **attestation**: a Circle
settlement reference that the owner records after reading the Circle Mint
statement — not an autonomous mint, and nothing but a recorded reference.

```solidity
struct Attestation {
    address payer;        // the Circle account holder (off-chain invoice/W-8 ref)
    address recipient;    // must read 0xc82A…46cf for the project's settlements
    uint256 amountUsdc;   // 6 decimals, exactly what Circle's statement shows
    uint256 datedAt;      // the Circle statement date, as stated
    uint256 recordedAt;   // block.timestamp when the owner recorded it
    bytes32 reference;    // the Circle transaction id, shortened (stated)
    bool active;
}
```

- Only `OWNER` may record or revoke an attestation; the record is not a balance
  and not a claim: the page must print it as stated beside the read.
- The reference is **stated** (off-chain). It is never treated as a chain
  transaction hash.

### B3. The gate (reads only)

| Function | What it reads | What it returns |
| --- | --- | --- |
| `settledUsdc()` | `USDC.balanceOf(settlementAddress)` with `decimals() == 6` | the live USDC read at `0xc82A…46cf` |
| `lastAttestation()` | this gate's own record | the last stated attestation, or `Unavailable` |
| `circleSettled(uint256 amountUsdc)` | the attestation, the read USDC balance and the recorded reference | true only when the attestation is active, the recipient is `0xc82A…46cf`, and the live balance covers the amount |
| `gatesReady(uint256 lockId)` | `SelectiveLayerPull.lockConfirmed(lockId)` and `EWBCreditBridge.outstandingDebt(lockId)` | a read-only summary: a failed read reverts as its own reason; the page prints `Unavailable`, never true |

- No function writes USDC, no function calls Circle, no function calls Aave.
- A settlement that Circle has not actually made on-chain may be **stated** by
  an attestation, and the page must print it as stated, with the block of the
  read beside it.

### B4. Decoded calldata the owner would sign (only after the fork proof)

| Call | Target | Selector | Args |
| --- | --- | --- | --- |
| Deploy | — | — | `CircleMintSettlementGate(USDC, settlementAddress, SelectiveLayerPull, EWBCreditBridge, maxAttestationUsdc)` |
| Record | the gate | `recordAttestation(address,uint256,uint256,bytes32)` | `(0xc82A…46cf, amountUsdc, datedAt, reference)` |
| Revoke | the gate | `revokeAttestation(uint256)` | `(id)` |

(Selectors are to be computed by `cast sig` and printed at signing time; none
is asserted here.)

---

## C. Fork proof — what ran and what is still owed

### C1. Ran, on Ethereum Mainnet through the Cloud Build verify stage

`SelectiveLayerPullForkTest`, 3 tests, **3 passed, 0 failed, 0 skipped**
(`selective-layer.log`, preview
`https://ewb-lock-adapter-k43i--preview.freemilk.app/selective-layer.log`,
harness branch `verify/selective-layer-fork`, from the source commit
`ring-fence-777`). No mock: the real verified vault `0x7048…07529`, its real
oracle `0x5A82…1bEe`, the real USDC `0xA0b8…eB48` and the real collection are
all read from the fork; only the two containers under test are deployed from
their own source, by the owner's prank. Real reads in the run:

- `USDC.balanceOf(0xc82A…46cf)` → `1324975` (1.324975 USDC), so the atomic
  token's supply read is `1324975000000000000` (1.324975 whole tokens).
- The atomic token deployed at `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` in
  the fork — the same address recorded for the ERC-6551 implementation, from
  the test contract's own nonce (a fork-VM artifact, not a claim).
- The verified vault's oracle pointer reads `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`;
  the vault reads `lockCount() == 0` and `tiersLocked() == true`.

Three earlier compile/runtime failures were fixed on the way and are recorded:
`_isTieredOracle()` called without its argument, a missing
`expectRevert(bytes4)` overload, and a `prank` consumed by the cap reads before
the layer's construction.

### C2. Still owed before any settlement call is signed

1. **Token lock + ERC-6551 binding on a route that clears** — the verified
   vault cannot lock a fresh 315 ETH right today (`tiersLocked()` true,
   `lockCount()` 0, and the single-floor oracle's 4.29 ETH floor far outside
   ±5 % of 315). Only a fresh `EWBWhaleVaultFresh` + `EWBFloorOracleFresh` +
   verified `EWBTokenBoundAccount` clears `lockConfirmed()`.
2. **The cherry-pick run** — `reserveRight` → mint (ID captured from the
   collection's callback) → `createAccount` + bind → `lockConfirmed` →
   `pull(lockId, amountUnits)` moving exactly one slice to `0xc82A…46cf`, with
   the second slice untouched and a third refused `AboveTrancheCount`.
3. **The adapter's own fork test** — `circleSettled` returning false with a
   stale attestation, `settledUsdc` matching the live USDC read, and the gate
   refusing while `outstandingDebt` is non-zero.
4. **The signing package** — chain 1, addresses, decoded calldata above, gas
   estimate, nonce 685. No signature until the fork log is returned and read.

### C3. Not covered

- No ERC-6551 account exists yet (the recorded implementation has no code).
- No Circle account, API key or webhook exists yet.
- No USDC has moved; the 1.324975 USDC at the settlement address is the only
  USDC read, and it is not a Circle funding.
- Aave, E-Mode 0, the section-6c cap and every layer token stay out of this
  layer.


---

## F. The credit line, as the owner states it

**Stated by the owner, not read from any chain:**

- The arrangement is a **credit line with Circle Mint**, in USD, drawn against
  the project's own stack.
- **Backed by the owner's stack:** the two 315 ETH locks (each inside its
  token's ERC-6551 account), the atomic ERC-20 slices, the L1T / L2T / L3T
  holdings and the owner wallet `0xc82A…46cf` itself. Nothing outside that
  stack — no third party, no pool, no Aave position — backs the line.
- Two-sided escrow: leg A is the confirmed lock inside its ERC-6551 account
  (`lockConfirmed(lockId)` true, oracle within ±5 % of the 315 ETH face, 636
  and 640 excluded); leg B is the USDC held in `UsdcEscrowLeg`, which also
  reads as the atomic token's backing address
  (`USDC.balanceOf(escrow) * 1e12 >= totalSupply`). `SelectiveLayerPull.pull`
  reads both and refuses if either is short.
- The line is a **facility, not a grant**: nothing is claimed as received
  until a USDC transfer from Circle is read on-chain at a block, with the
  project's own USDC (1.324975 at `0xc82A…46cf`) kept apart from it.
