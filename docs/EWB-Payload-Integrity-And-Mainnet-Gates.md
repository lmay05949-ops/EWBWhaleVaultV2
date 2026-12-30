# Payload integrity and Mainnet readiness gates

The fresh certification workflow (`.github/workflows/funded-delegator-mainnet-fork.yml`)
separates two independent gates so a calldata mismatch is never confused with an
authenticated RPC failure:

| Gate | Verifies | RPC needed |
| --- | --- | --- |
| `fresh-payload-integrity` | Payload file SHA-256 `6435afc7…61df`, chainId 1, creation transaction (`to = null`), creation bytecode and ABI-encoded constructor arguments separately, argument round-trip, creation bytecode SHA-256 and calldata Keccak-256 | No |
| `fresh-mainnet-readiness` | Authenticated RPC, nonce, deployed code, ownership, collateral and delegation via the live readiness fork test | Yes |

Notes:

* The deployment payload is a **contract creation** (`to = null`), so it has
  **no four-byte function selector**. The creation bytecode and the
  ABI-encoded constructor arguments `(address,address)` are split and checked
  separately; the arguments are decoded back to the two admin addresses.
* **SHA-256** is used for bytecode/manifest hashes (for example
  `creation_bytecode_sha256`); **Keccak-256** is used for calldata
  (`calldata_keccak256`). They are recorded separately and are not
  interchangeable.
* The frozen payload is never modified. A difference between its creation
  bytecode and the currently compiled `EWBAtomicDrawdownDelegatee` source is
  recorded as `compiledSourceMatchesPayload: false` with a warning, not an
  altered artifact.
* `fresh-mainnet-readiness` needs the `fresh-payload-integrity` gate to pass
  first. If `MAINNET_RPC_URL` is missing it skips with a blocked result; if the
  RPC fails validation it reports `RPC_FAILURE: …` distinctly from payload
  integrity.

Latest result: the offline payload gate was implemented and pushed; the RPC
gate is blocked by the configured `MAINNET_RPC_URL` secret failing chain-ID
validation. No offline verification claim is made beyond what the workflow
prints; nothing is signed or broadcast and Financial HOLD remains active.
