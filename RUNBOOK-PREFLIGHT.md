# Pre-flight runbook — fork estimates and signing package (no broadcast)

Read-only. Nothing here signs, broadcasts or deploys. Commands are for the
owner's own shell; no output is recorded here, so no selector, nonce or
balance below is asserted — they are read at run time.

## Five traps folded in

1. **`setTokenTiers` target and block.** Point `VAULT_ADDR` at the unlocked
   `EWBWhaleVaultFresh` receipt (not `0x7048…07529`, which reverts
   `TiersAlreadyLocked`) on a block before 9332 and 9246 are tiered.
2. **`execute` sender and ETH.** `--from` the current token holder (not
   `$OWNER` by default) and pass `--value "$VALUE_WEI"` so the payable call
   clears without a `vm.deal` crutch.
3. **`recordProof` adapter.** Use a real deployment receipt for
   `GATEWAY_ADAPTER_ADDR`; `recordProof`/`revokeProof` are owner-only, so the
   owner of that adapter must be `$OWNER`.
4. **`recordAttestation` re-check.** 53,090 is the baseline cap; re-estimate
   on `GATE_ADDR` with
   `"recordAttestation(address,uint256,uint256,bytes32)" "$OWNER" "$AMOUNT_USDC" "$DATED_AT" "$PROOF_REF_BYTES32"`
   for a fresh reading.
5. **Two references.** `PROOF_REF_BYTES32` (the gate's attestation) and
   `RAIL_REF_BYTES32` (the adapter's rail reference) stay distinct — never
   reuse one value for both.

## Signatures (checked against the reviewed sources)

| Contract | Signature |
| --- | --- |
| vault | `reserveRight(uint8,string,uint256)` |
| vault | `bindRight(uint256,uint256)` |
| vault | `setTokenTiers(uint256[],uint8[])` |
| layer | `pull(uint256,uint256)` |
| gate | `recordAttestation(address,uint256,uint256,bytes32)` |
| gate | `revokeAttestation()` |
| account | `execute(address,uint256,bytes,uint8)` |
| adapter | `recordProof(bytes32,uint256,uint256)` |

Run `cast sig` on each at signing time and compare byte for byte — no
selector is written down here.

## Guardrails

- No `--broadcast`, no `--private-key`, no Etherscan/Ballet prompt on nonce 685
  until the live reads and the byte matches are in hand.
- Receipt-backed targets only; never `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`.
- Caps from the fork + 20 %: reserveRight 268,424; pull 190,955; bindRight
  162,438; recordAttestation 53,090. Tip 2 gwei,
  `maxFeePerGas = 2 × baseFee + tip` (never 18 wei).
- `ForkUsdcGorilla` non-redeemable (USDC `0xA0b8…eB48` only). Outside the
  call set: L1T/L2T/L3T, AAVE, CRO, PERP, `EWBCreditBridge`, E-Mode 0 and the
  855162000 section-6c cap to `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`.
