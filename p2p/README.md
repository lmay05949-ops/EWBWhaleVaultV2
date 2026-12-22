# Private USDC offer screen for Ballet

Offline only. No marketplace feed, listing, acceptance, custody, borrowing or signature. No lender or money is provided. The proposed scope is only the deed interests for 9332, 9246 and 8949. No PWN integration. The existing certificate cannot pass from custody to a default claimant and the required live collection records remain unverified.

With Node 22+ run `node --test p2p/screen.test.mjs`. Copy empty.json outside the repository. Keep offers private. Run `node p2p/screen.mjs /path/to/private.json --watch` to recheck edits and expiry locally until Ctrl+C. Recheck at decision time. No watcher runs when the program is closed.

Set policy.days to the desired exact integer term and policy.maxBps to your maximum simple annual cost in basis points (100 basis points equals 1%). Both default to null. The 730 day upper bound is the proposed lock period. Separately verify maturity fits inside the actual remaining lock.

Add one object per offer to quotes. See screen.test.mjs for fictional input only. Use Ethereum chainId 1, currency and beneficiary as specified in screen.mjs, the public lender address, structure private-deed-only, ordered numeric ids, expires in Unix seconds, days as a positive integer. Confirm all four exclusion flags from the full terms before setting false. Reject any ambiguous conditions, extra fees, variable rates, side payments or instalments. net and totalDue are digit strings in millionths of USDC. Target net is 50000000000 after deductions. totalDue includes every repayment cost at maturity. Annual cost is (totalDue minus net) divided by net times 365 divided by days, rounded up in basis points. This is a screening metric only.

Inputs are untrusted summaries. Before any reliance independently check signed terms, lender identity and funding, control of the deeds, enforceability, exact scope of recovery, maturity and payment path. No approval or execution is implemented.