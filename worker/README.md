# EWB deed readiness Worker (read-only)

A new, independent Cloudflare Worker in `worker/`. It reads the EWB deed
preparation state and never writes: no wallet, no signing, no transaction, no
activation. Every response carries `readOnly: true` and `financialStatus: "HOLD"`.

## Routes (GET only)

| Route | What it returns |
| --- | --- |
| `/api/config` | public addresses, expected runtime SHA-256 hashes, selector verification, RPC provider state (no secret, no endpoint URL) |
| `/api/oracle` | `EWBFloorOracleFresh` values: tier 0 (315 ETH), tier 1 (22 ETH), `getFloorPriceETH()`, ETH/USD, staleness settings |
| `/api/deeds` | ERC-6551 accounts `#761` and `#871`: registry-derived address, token binding, code, `deedAuthority`, `deedSigner`, revocation |
| `/api/activation` | independent contract-link, signature-approval and activation checks (never just a single `enforced()` call) |
| `/api/bytecode` | runtime SHA-256 of implementation, vault, authority and oracle against the deed manifest (constructor immutables zeroed over the recorded byte ranges before comparing with the template hash) |
| `/api/readiness` | all of the above in one pinned-block snapshot |

Non-GET answers `405` with `Allow: GET`; unknown `/api/*` answers `404` JSON.

## Safeguards

- **Alchemy RPC only.** `ALCHEMY_API_KEY` or an `https://*.g.alchemy.com` URL.
  If neither is set the Worker answers a structured `503` retry; the public RPC
  used by other workflows is never a fallback.
- **Pinned block.** `?block=<decimal>` pins every read to one block. Without it,
  the Worker uses `DEED_PINNED_BLOCK` if set, else the current head, and reports
  the block number and timestamp in the response.
- **No historical Oracle V1 fallback.** The Worker reads only the configured
  `EWBFloorOracleFresh` (`DEED_ORACLE_ADDRESS`). The old Oracle V1
  `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` is reference-only and never
  called. A missing fresh oracle is `unavailable`, never Oracle V1.
- **Failed reads are null, never zero.** Any failed or short RPC answer becomes
  `{ status: "unavailable", value: null }`; nothing is coerced to `0`.
- **Selectors.** `selectorsVerified` is computed on every request from a fresh
  known-answer run of the offline Keccak-256 selector helper (`src/selectors.mjs`),
  never assigned by hand. Bytecode SHA-256 hashes stay distinct from Keccak-256
  calldata selectors.
- **Independent activation checks.** `/api/activation` checks owner, controller,
  authority/vault links, `deedHash`, `whaleLockId`, `locked`, `enforced(now)`,
  the authority floor against the fresh oracle tier 0 (315 ETH), both registry
  accounts, both independent signature approvals, vault lock bindings, and each
  account's code, token binding, `deedAuthority`, `deedSigner` and revocation.
  `activationVerified` is true only when every check passes.
- **Secrets stay server-side.** The Alchemy key is used only in the Worker and
  redacted from error text. `/api/config` exposes neither the key nor the URL.

## Configuration (Worker secrets/vars)

| Name | Required | Meaning |
| --- | --- | --- |
| `ALCHEMY_API_KEY` | one of | Alchemy API key; the endpoint URL is built server-side |
| `ALCHEMY_MAINNET_RPC_URL` | one of | Alchemy Mainnet HTTPS URL (`*.g.alchemy.com`) |
| `DEED_ORACLE_ADDRESS` | for oracle/activation | fresh `EWBFloorOracleFresh` |
| `DEED_VAULT_ADDRESS` | for activation | `EWBUnmintedRightsVault` |
| `DEED_AUTHORITY_ADDRESS` | for activation | `EWBMintingRightsAuthority` |
| `DEED_IMPLEMENTATION_ADDRESS` | for deeds/activation | `EWBUnmintedDeedAccount` |
| `DEED_ACCOUNT_761`, `DEED_ACCOUNT_871` | optional | expected ERC-6551 account addresses |
| `DEED_ORACLE_RUNTIME_SHA256` | optional | expected fresh oracle runtime SHA-256 |
| `DEED_PINNED_BLOCK` | optional | default pinned block when `?block=` is absent |

## Tests

```sh
cd worker
npm test              # node --test test/*.test.mjs (keccak, selectors, worker mocks)
npm run secret-scan   # no keys, encoded URLs, private keys or seed phrases
node scripts/pinned-block-check.mjs   # live Alchemy pinned-block check (skips without RPC)
```

The GitHub workflow `.github/workflows/worker-tests.yml` runs the offline tests
and secret scan, then the pinned-block live check only when an Alchemy secret is
available. The live check wraps `fetch`, asserts the pinned block is reported on
every route, and proves the historical Oracle V1 was never called.

## Boundaries

Read-only surface only. No deployment, no signing, no borrowing, no activation;
the financial HOLD stays in force until Ballet signs outside GitHub.
