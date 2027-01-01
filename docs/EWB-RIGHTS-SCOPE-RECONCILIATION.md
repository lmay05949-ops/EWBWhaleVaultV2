# Rights scope reconciliation — deed EWB-DEED-636-640-v1

Status: **proposed, not certified on-chain.** No minting, no wrapper deployment,
no trading.

## The numbers, as agreed

| Item | Count | Note |
| --- | --- | --- |
| Unminted rights in the collection read | 9,319 | proposal reference figure |
| Proposed secured rights in the deed | 9,309 | the secured scope |
| Specific exclusions from the deed | 10 | to be listed by their token IDs |
| Lock 2 (tokens #636 and #640) | 2 tokens, 630 ETH face, expiry 0, active | **recorded separately** — WhaleVault V2 `0x7B9f…9A08` lock ID 2 |

`9,319 − 10 = 9,309`. The locked pair #636/#640 is recorded separately from the
9,309 and must not be double-counted in the secured scope.

## Open items before certification

1. The 10 excluded token IDs must be named so the 9,309 can be identified
   (9,319 minus those 10).
2. The deed text still reads "630 ETH … rights referenced in clause 3: #636 and
   #640". If the secured scope is 9,309, the deed text must say so and its
   keccak changes: the current deed hash
   `0x36313309a16912a3c87783e3fa178114e30e3ced6e7e3913385e376f05fb3252`
   commits to the present wording.
3. The 9,309 is a stated scope; on-chain enforcement over those rights does not
   exist yet (the ERC-6551 implementation `0x0651…25dc` has no code).
