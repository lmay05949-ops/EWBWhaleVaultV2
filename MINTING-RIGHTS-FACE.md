# How the ETH face value is supported by locked minting rights

Read-only clarification, recorded 2026-12-15. No code was deployed or called.

## 1. What the 630 ETH is

The 630 ETH figure is an **ETH-denominated recorded face value**. It is not a
claim that 630 ETH has been deposited, or is held, in the vault or in the
ERC-6551 ring-fence.

## 2. The architecture beneath the face value

The underlying collateral architecture starts with **NFT minting rights**:

- the vault assigns **tiers** to token IDs;
- it calculates **ETH and USD face values** using its configured valuation
  mechanism;
- it records locks through `lockMintingRights(tokenIds, purpose, expiresAt)`;
- once locked, the corresponding minting rights are marked **unavailable** through
  the vault's own lock accounting.

Each lock records its **token IDs, ETH face value, USD face value, timestamp,
expiry, active status and purpose**. The contract exposes functions to inspect,
revalue and unlock these records.

This is a **recorded collateral-value framework based on restricted minting
rights**. The recorded ETH face value is therefore distinct from ETH actually
deposited into a contract.

## 3. The ERC-6551 ring-fence is a separate record

The separate ERC-6551 ring-fence (`EWBRingFence6551`) is intended to govern ETH
associated with **its own locks**. Its recorded 630 ETH face must **not** be
represented as:

- cash collateral;
- ETH reserves; or
- funds available to Circle.

## 4. Circle and what the ABI does not establish

Circle is the intended USDC lender. Any lending against these minting rights
requires an independently defined and verified **credit bridge, valuation,
authorisation and settlement mechanism**.

The supplied ABI alone does not establish that:

- Circle has received ETH;
- USDC has been issued; or
- the recorded face value is immediately borrowable.

## 5. Status

| Item | Status |
| --- | --- |
| Minting-rights lock architecture | represented in the supplied ABI |
| Recorded collateral valuation | represented in the supplied ABI |
| Actual ETH backing | **a separate verification requirement** — not established |
| Deployed operation | **a separate verification requirement** — not established |
| Circle authorisation | **a separate verification requirement** — not established |
| Available borrowing capacity | **a separate verification requirement** — not established |

The ABI in `abi/EWBWhaleVault.json` names `lockMintingRights`,
`unlockMintingRights`, `lockCount`, `getLock`, `setOracle`, `tokenTiers` and
`setTokenTiers`; the values those functions hold are not read here, and no figure
is inferred for them. See `AUDIT-6551.md` for the findings on the two ERC-6551
contracts, where the recorded face is treated as neither a balance nor Circle's
recoverable amount.
