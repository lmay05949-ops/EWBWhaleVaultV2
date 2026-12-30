# Two-right WETH review

Source only. No deployment or signing approval. The standalone EWBTwoRightWETHHandshake is the candidate delegatee. Existing deployment scripts and legacy contracts are unchanged and must not be used to activate this route.

## Roles and conditions

Ballet proposes the document hashes and receives WETH. The configured provider accepts the exact commitment and carries Aave variable debt. The provider needs eligible collateral and a 20 WETH variable debt delegation to this contract. Neither old token-bound proxy can execute this route. No ERC-6551 approval, funding or control is assumed.

The candidate reads an existing WhaleVault V2 lock containing only 761 and 871. Both must be unminted and assigned EPIC. The required 630 ETH face is a record, not collateral credited by Aave. The agreement must have at least 730 days remaining at binding and the lock must cover the expiry. Allow time between locking and binding. No lock, tier change or legal lien is created by this code.

A single 20 WETH draw consumes the full cap. Repayment remains the provider's responsibility through Aave. Cancellation does not revoke token delegation. The health factor checks at draw do not protect against later liquidation.

## Remaining review

Verify the unverified V2 implementation, lock ABI, valuation authority, oracle rules, and ability to prevent early release or minting during outstanding debt. Obtain independent review of the agreement, evidence, provider, code hashes and controls. Confirm the exact supported chain and funded route in a pinned fork before any signing. No automatic payout, ongoing lien enforcement or repayment scheduler is included.

Local mock suite with Solidity 0.8.19

`forge test --match-contract PairWETHTest`
