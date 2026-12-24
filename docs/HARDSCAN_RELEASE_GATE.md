# HardScan release gate — HOLD 0/12
Baseline 877a5f0. Ethereum chain 1. Historical block 26685509; also capture latest block and hash.
Anchor: 0x41c8b00093855785d3fb7C1dc1A4c8e5228e4fe9 (unverified).
Beneficiary: 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf (Ballet).
Proposed revolving cap 1000000 USDC; initial draw 160000 USDC (160000000000 raw). Verified drawable credit: zero confirmed.
HardScan and independently verified associated commercial rights only. Exclude physical artwork, other NFTs and minting rights. Trademark is supporting evidence, not a separate pledge.
No deployment, signing, broadcast, public RPC fallback or release bypass.
## Mandatory gates
All pending:
1. Authenticated archive RPC, chain ID and pinned block verification.
2. Runtime code and hash at historical and current blocks.
3. Resolve proxy/beacon/clone and audit implementation ABI/source.
4. Independently authenticated HardScan identity, deed and commercial rights.
5. Independent NAV signer, report hash, freshness and expiry.
6. NAV adapter compatibility, bounds, replay protection and fail-closed tests.
7. Enforceable lien, no conflicting pledges, actual repayment and elapsed-term release.
8. Independent executed unexpired lender commitment.
9. Aave eligible collateral/delegation and live capacity, or explicitly Disabled.
10. Circle authenticated authorization and settlement liquidity, or explicitly Disabled.
11. Authenticated fork exact 160000 USDC draw and repayment; no fabricated funds or impersonation counted as live evidence.
12. Fresh-state decoded unsigned payload, exact beneficiary, chain, target, amount and calldata. Manual Ballet approval only.
Disabled routes contribute zero liquidity; at least one funded authorized route required. Disabled is not Approved.
## Credit math
C = max(0,min(V*H*L-D-E,F,Q)), using saturating subtraction and conservative rounding, USDC six decimals. V independent USDC-normalized NAV, H haircut retention, L advance rate, D outstanding principal plus interest/fees, E senior encumbrances, F remaining contractual revolving headroom (cap less outstanding principal and any other contractual reservations), Q incremental available authorized non-overlapping liquidity. Conflicting lien or missing mandatory evidence forces C=0. No double subtraction of debt from F or Q. No double-counted collateral across rails. 
## Evidence
Record commit, run/job IDs, UTC, chain ID, block number/hash, artifact hashes, independent signer authority and expiration. Do not publish confidential deeds or credentials. Fork tests do not establish off-chain title or commercial approval. Prior 209 regression tests are diagnostic only. Gate 12 withheld until gates 1–11 satisfied or applicable rail explicitly disabled. No CI signing or broadcast.
