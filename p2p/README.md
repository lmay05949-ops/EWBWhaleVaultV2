# Private USDC offer screen for Ballet

Offline only. No marketplace feed, listing, acceptance, custody, borrowing or signature. No lender or money is provided. The proposed scope is only the deed interests for 9332, 9246 and 8949. No PWN integration. The existing certificate cannot pass from custody to a default claimant and the required live collection records remain unverified.

With Node 22+ run `node --test p2p/screen.test.mjs`. Copy empty.json outside the repository. Keep offers private. Run `node p2p/screen.mjs /path/to/private.json --watch` to recheck edits and expiry locally until Ctrl+C. Recheck at decision time. No watcher runs when the program is closed.

The fixed term is 24 calendar months from funding in UTC. February 29 rolls to February 28. Keep policy.months at 24. Set policy.lockedAt from the verified vault timestamp in Unix seconds and policy.maxBps to the maximum simple annual cost in basis points (100 basis points equals 1%). Missing limits or lock time hold offers. The full term must fit within the 730-day lock. A 731-day term fails, and a 730-day term requires simultaneous lock and funding.

Add one object per offer to quotes. See screen.test.mjs for fictional input only. Use Ethereum chainId 1, currency and beneficiary as specified in screen.mjs, the public lender address, structure private-deed-only, ordered numeric ids, expires (quote expiry), start (funding time) and maturity in Unix seconds. The screen calculates elapsed days. Confirm all four exclusion flags from the full terms before setting false. Reject any ambiguous conditions, extra fees, variable rates, side payments or instalments. net and totalDue are digit strings in millionths of USDC. Target net is 50000000000 after deductions. totalDue includes every repayment cost at maturity. Annual cost is (totalDue minus net) divided by net times 365 divided by days, rounded up in basis points. This is a screening metric only.

Inputs are untrusted summaries. Before any reliance independently check signed terms, lender identity and funding, control of the deeds, enforceability, exact scope of recovery, maturity and payment path. No approval or execution is implemented.
