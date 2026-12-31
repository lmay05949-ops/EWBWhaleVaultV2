# 50 WETH adapter configuration — unit-test review

**Proposed configuration only. No deployment, funding, signing, broadcast, or authorization to draw.** This review does not change the existing financial status, activation gates, deployed state, or 20 WETH defaults. It contains no executable transaction payload.

Use the existing `EWBMintingRightsAuthority` and `EWBAaveDrawdownBridge` together, not the 365-day private pool or the separate fixed-20-WETH USDC settlement adapter.

| Parameter | Target |
| --- | --- |
| Asset | Mainnet canonical WETH |
| Authority shared facility cap | 50 WETH |
| Bridge lifetime cap | 50 WETH |
| Bridge cumulative draw limit | 50 WETH |
| Rights | Unminted #761 and #871 |
| Declared face | 315 ETH each, 630 ETH combined (not deposited collateral) |
| Security term | 730 days minimum |
| Minimum health factor | 2.0 before and after draw |
| Settlement | Ballet only, 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf |

The existing owner-only setters support configuring all three caps before any draw. The bridge and authority enforce the limits independently in the same transaction. The source defaults remain 20 WETH for the existing route. A new 50 WETH review must not reuse a deed already pledged for another live facility.

The owner's draw signature must target the verified EWB bridge; the bridge invokes the canonical Aave V3 Pool. A direct Pool borrow bypasses EWB deed and cap checks and is not this secured route. Aave still requires adequate eligible supplied collateral and provider-approved WETH delegation; a deed face is not Aave collateral. ERC-6551 deed validation is not custody or independent prevention of an external mint.

Unit test: `test/FacilityCap.t.sol::testFiftyWethFacilityEnforcesCapSettlementAndRelease`. It uses local mocks and checks exact 50 WETH configuration, excessive draw rejection, Ballet settlement, shared debt accounting, cap freeze after a draw, and release only after maturity and repayment. This review does not require a fork test. Mock balances and mocked health factor do not establish live funding or available capacity.

Before any separate signing approval: read the actual deployed and verified bridge, authority, vault, and accounts, confirm the matching bound deed, cap settings, zero conflicting debt or pledge, live funded collateral, delegation, reserve liquidity and health factor. No predicted address or unverified implementation is a signing target.
