# 50 WETH private facility — lender sheet

Status: **PROPOSED — no lender, no funds, nothing signed.** Live reads at
Ethereum Mainnet block **26,752,448**. Benefit of the doubt not assumed: figures
are listed with what was read and what is still stated.

## The ask

| Term | Value |
| --- | --- |
| Facility | **50 WETH** (or 50 ETH wrapped to WETH) |
| Route | **private lending** — the lender sends WETH; no Aave collateral is required |
| Beneficiary | Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Term | 730 days proposed |
| Interest | to be agreed |
| Security | EWB rights **#761 and #871**, declared deed face 630 ETH (315 ETH per right) |
| Delivery of funds | lender → Ballet `0xc82A…46cf`, or → the ERC-6551 account once it exists |

## What is verified on chain today (block 26,752,448)

| Holder | WETH |
| --- | --- |
| ERC-6551 #761 `0xdd09…cf30` | 0 |
| ERC-6551 #871 `0x282f…f642` | 0 |
| WhaleVault V1 `0x7048…7529` | 0 |
| MintingRightsVault `0x2E4C…738D` | 0 |
| DeltaVault `0x173e…C12D` | 0 |
| Ballet `0xc82A…46cf` | 0 (ETH 0.0143) |

Also verified: the shared implementation `0x06515f6b597c272debd24f58f23f98a59d6e25dc`
has **no bytecode**, the two existing #761/#871 proxies are inert 173-byte
proxies, and #761/#871 are **unminted** (`ownerOf` reverts).

## What the security is and is not

- The **630 ETH** is the declared deed face of rights #761 and #871 (315 ETH
  each), a valuation of the minting rights, **not ETH or WETH held** and not
  withdrawable cryptocurrency.
- The security is the signed deed over those rights; enforcement, priority and
  default remedies are contractual and have to be accepted by the lender.
- On the current `EWBTokenBoundAccount`, `owner()` reads `ownerOf(tokenId)`.
  While #761/#871 are unminted the account has no owner and cannot `execute`;
  so funding/supply from the account waits until the lender says whether the
  agreement requires **minted NFTs** or **unminted minting rights**. Nothing has
  been minted.

## Terms the lender needs to set

1. Lender name and funding wallet address.
2. Interest rate and accrual, and whether repayment is in WETH or USDC.
3. Draw mechanics: one transfer or staged; to Ballet or to the account.
4. Default terms, notice periods, and how the deed security is enforced.
5. Minted NFT or unminted right as the pledged object.
6. Whether the lender wants the 20 WETH Route One wrapper (a separate 10,000
   USDC Aave draw) kept distinct from this 50 WETH facility.

## Alternative, for comparison

If the lender instead prefers the **Aave credit-delegation** route, a provider
must supply collateral to Aave and delegate borrowing: at an 84% liquidation
threshold and an HF 2.0 floor, carrying a 50 WETH debt needs
`2 × 50 / 0.84 = 119.05 WETH` of supplied collateral, a separate agreement, and
the real market parameters re-read before it is used. No such provider exists
today.

## Nothing has moved

No minting, deployment, signature or transfer. This sheet is a negotiating
document only.
