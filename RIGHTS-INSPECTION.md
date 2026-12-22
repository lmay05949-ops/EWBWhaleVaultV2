# Three-right collateral inspection

This test branch does not list, approve, transfer, borrow or liquidate. Run forge test --match-contract CollectiveReadiness -vvv with FORK_RPC_URL and FORK_BLOCK_NUMBER set to an Ethereum Mainnet endpoint and block. No signing key is used.

The new inspection helper takes a vetted gate instance and reads its vault. Independently verify addresses, code and chain first. Treat errors as unknown. Exact scope checks the recorded lock only. Native balances exclude ERC-20s, NFTs, other accounts bound to each NFT and off-chain rights. ERC-165 probes report advertised interfaces only. A linked bridge is not evidence of funding or settlement.

The test calls a new, harmless witness through each newly created account with zero value while the rights record is active. This checks retained control. It does not simulate a marketplace accepting collateral. The debt test uses TestExposure, not a real lender or final payment record.

## Conditions before considering a lender

- Gondi describes custody of NFT or bundle collateral. See https://www.gondi.xyz/audits/v2-quantstamp-audit.pdf
- Arcade LoanCore takes collateral ownership. An Arcade AssetVault is represented by its own NFT. See https://github.com/arcadexyz/arcade-protocol
- PWN describes token collateral held in escrow and claimable on default. See https://github.com/PWNDAO/pwn_docs/blob/main/faq.md

The current mandate excludes parent NFT transfers and approvals. A vault entry alone is not transferable collateral. Do not pledge an account or its contents based on a rights record. Do not assume any offer, collection eligibility or valuation. No production market addresses are wired here.

Require the actual minting authority to apply the restriction to all exercise paths for these three IDs only, prevent duplicate pledges, preserve unrelated assets, and maintain restriction while debt survives expiry. Require final settlement of principal and agreed charges and a verified default process limited to the contractual obligation. Resolve the gate's expiry cutoff for overdue debt. Obtain separate lender agreement on what rights can be escrowed and recovered before integration. Keep certification disabled until independently verified.
