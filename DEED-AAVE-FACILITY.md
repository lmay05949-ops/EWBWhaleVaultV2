# EWB deed / Aave V3 facility integration — draft / HOLD

Based on deed checkpoint 4a18d88b4bc455c13bc03041afa3adfb6d20c2ce, not the separate #6234 prototype. No existing deployed contract or deed schedule is modified. IDs 9332 / 9246 / 8949, faces 315 / 315 / 22 ETH, certificate 1, and 730-day release term are retained. Face is not liquid ETH, an appraisal, or eligible Aave collateral.

## Link

The new EWBDeedAaveFacility implements the existing IFinalFacility interface and is its own restricted certificate custody destination. It fixes the wallet as BALLET 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf, the draw as 10,000 USDC and the pool/debt token as Ethereum Aave V3. A distinct independently funded delegator must expressly accept the facility and approve exactly 10,000 USDC variable debt delegation; actual Aave collateral, zero existing debt and HF >= 1.5 are mandatory. This is a proposed counterparty structure, not an existing commitment or offer.

Proposed contract order (do not execute on Mainnet): facility -> unchanged deed escrow (facility and custody both facility address) -> bindIssuer -> actual collection encumbrance verification and lockAndMint -> bindTerms -> delegator acceptance and delegation -> certificate custody -> one atomic draw. Setup requires multiple transactions. The last draw is one owner transaction, with balance delta and post-borrow health checks. Do not supply any amount or sign approval before independent review and confirmation of which assets are pledged. The three rights stay under the original lock policy, not as Aave reserve assets.

## Debt and release

Aave variable USDC debt, including accrued interest, is read from the delegator, not the deed face. The prototype attempts full repayment through the official Aave Pool and returns the certificate only after the entire tracked debt is paid through this facility. Undrawn cancellation is distinct. Release of the original deed always remains subject to its original term and settlement checks. A matured unpaid draw can cause the funded delegator to request the original deed default recording. No new asset-sale, seizure, foreclosure or distribution power has been added. Recovery receipt queries deliberately revert because no real provider exists.

## Limitations

- The actual collection must support and genuinely enforce encumber/encumbrance/releaseRight. The deed branch positive tests use a replacement test collection and the actual-collection negative test expects no issuance. Do not deploy fixtures or substitute an attestation for the actual hook.
- Aave only recognises supplied reserve collateral; the delegator bears debt and liquidation risk. The certificate cannot itself create borrowing power.
- The facility requires a distinct funded delegator with no prior debt; its external owner could act independently. Aave debt is account-level, not per-loan. Matching scaled debt is a conservative check for common external changes, NOT proof of full exclusivity or history; an isolated dedicated account and independently enforced restrictions are required. External repayments, liquidation, unrelated loans, or residual rounding may strand the certificate until a separately reviewed reconciliation path exists. No emergency override is provided.
- Aave does not have this deed's fixed maturity. It is a contractual facility term; default does not trigger Aave liquidation automatically. The configured limits do not prove sale proceeds or legal title or validate the deed digest's actual content.
- No foreclosure/receipt settlement, partial repayment, dispute resolution or independent production audit. Aave liquidity, funding, collection authority, custody and exact bytecode remain unverified.
- Local tests use existing fixtures only: scope and receipt refusal, consent before draw, mandatory custody, undrawn cancellation without term bypass. They are not a live lending proof. A separate exact-address fork including real collection hooks and real funded delegatee plus lender consent is required. The starting checkpoint's all-suite CI was failed (143 passed / 31 failed).
- The separate 6234 single-account draft PR is not the three-right route and must not be merged as though it were.

No deployment, transfer, approval, lock, signature, lender acceptance or borrowing has taken place.
