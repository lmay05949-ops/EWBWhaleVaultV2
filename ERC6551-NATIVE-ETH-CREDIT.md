# ERC-6551 native ETH revolving credit — proposed, inactive

Target chain: Ethereum Mainnet (1). Candidate NFT #6319; collection, ownership and tier must be verified. Intended beneficiary: 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf. No WETH, Aave, USDC conversion or access to Atomic reserves. No deployment or borrowing authorized by this document.

## Facility requirements
- Resolve canonical ERC-6551 account using verified implementation, collection, chain, salt and token ID. Verify account control and prevent ownership transfer from bypassing collateral enforcement.
- Independent lender supplies actual native ETH and explicitly accepts enforceable collateral. No face value or deployment ceiling is cash. Lender, limit, interest, fees, maturity and valuation remain unset. Borrowing defaults disabled.
- Draw to approved beneficiary or authorized merchant only, bounded by available liquidity and unused credit. Record debt before external transfers; revert atomically on failure. Repayment restores principal availability only within agreed limit and term. Define interest and repayment allocation before activation.
- Separate collateral from lending liquidity; prevent double pledge and unauthorized recovery. Default-only recovery after agreed maturity and outstanding debt, bounded by lien and claim; preserve surplus. No access to existing Atomic USDC reserves or excluded rights 636/640.
- Direct on-chain merchant spending is distinct from card network spending. Visa/Mastercard/Apple Pay require an approved issuer, processor, compliance onboarding and merchant settlement agreement; none is connected.

## Release gates
1. Read-only verify NFT ownership, account implementation, account address, balances, existing liens and transferable rights.
2. Obtain lender commitment and agreed terms; implement isolated facility and collateral controls.
3. Test unauthorized draw, zero funding, credit cap, repeated draws, repayment, interest, maturity, ownership transfer, reentrancy, failed transfer, default recovery and surplus conservation. Run full fork suite; resolve failures before deployment.
4. Review bytecode, audit, simulate deployment and each owner call. Obtain separate explicit approval and wallet signatures. No automatic broadcast.

Status: design only. No account issued, card issued, lender committed, credit approved, or ETH transferred.
