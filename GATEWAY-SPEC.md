# Alternative settlement gateway — spec note

Read-only design note. No contract is compiled beyond the fork run, nothing is
signed, deployed or broadcast. `ForkUsdcGorilla` is unchanged: no redemption,
no LTV, no APR, no bridge read, no gateway read.

## 1. Guardrails

- **The gate is an interface, not a coupling.** `SelectiveLayerPull.pull` reads
  the lock, the USDC escrow leg, the atomic token and — only if wired — an
  escrow/debt read. A settlement rail is a separate read-only adapter. The
  Circle path stays as `CircleMintSettlementGate`; a second rail is
  `SettlementGatewayAdapter`.
- **`SettlementGatewayAdapter`** answers the two calls the spec asks for:
  `railSettled(bytes32 ref)` and `settlementRef()`. It records only an
  owner-stated proof (`recordProof`, `revokeProof`) and reads it back
  (`proofOf`). Immutable, non-proxy, no delegatecall, no selfdestruct, no
  funds moved.
- **No silent debt or oracle creep:** `EWBCreditBridge` is not read by
  `ForkUsdcGorilla`; L1T / L2T / L3T, AAVE, CRO, PERP, the Aave-side terms
  (E-Mode 0, the 855162000 section-6c cap to
  `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`) stay outside.
- **Fork-VM addresses are never targets:** `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`
  and every other VM create address stay out of every target/config table.

## 2. Candidate rails (pick one; the adapter does not care which)

| Rail | What the proof is | Why it fits |
| --- | --- | --- |
| OTC / institutional exchange desk | a signed trade or escrow reference from the desk | one-off or structured USDC ↔ fiat conversion once KYB is cleared; no Circle Mint account id needed |
| Corporate fiat off-ramp | a settlement reference for a named GBP/USD/EUR account | when proceeds must land in a named settlement account; needs entity KYB and purpose code |
| Private-credit / RWA facility | the facility's own drawdown reference | the facility terms (rate, LTV, covenants) govern; the chain only reads the proof |
| Custody / routing layer | a routing or whitelist reference | only where treasury policies are run there; it must not alter the cold-wallet signing rule |

## 3. Behaviour proved on the fork

`SettlementGatewayAdapter` on a Mainnet fork, no broadcast:

- `railSettled(ref)` false before any proof, and false for a reference that was
  never recorded.
- After the owner's `recordProof(ref, amountUsdc, datedAt)` with `datedAt` now:
  `railSettled(ref)` true and `settlementRef()` returns the reference.
- After `revokeProof(ref)`: `railSettled(ref)` false again (a revoked proof).
- A proof dated older than `maxAge`: `railSettled(ref)` false (a stale proof).
- `proofOf(ref)` returns the amount, the dated-at, the recorded-at and the
  active flag as recorded.

## 4. Why the Circle `personal_sign` can wait

`CircleMintSettlementGate` stays wired as one implementation; the Circle Mint
§C address-proof message is no longer a prerequisite for wiring a rail — it is
kept in reserve, and still needs its Circle account id before it is signed.

## 5. Pre-sign packet (still gated)

- Fresh RPC read of nonce 685 and the ETH balance at
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (last read: nonce 685, block
  26677711; about 0.062 ETH short of the 0.1 ETH mint price before gas).
- Deployment-receipt target addresses — no fork-VM address is reused.
- `cast sig` selectors with decoded calldata.
- Gas at the fork estimate + 20 % with an explicit tip buffer (never 18 wei).
