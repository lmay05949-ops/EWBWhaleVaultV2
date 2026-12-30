# Unminted deed role candidate

Financial HOLD. No mainnet approval, deployment or signing. The original EWBTokenBoundAccount source is unchanged. The separate EWBUnmintedDeedAccount runtime is NOT covered by its certificate. Never replace its hash based solely on a local build.

This candidate is scoped to Ethereum mainnet and unminted EWB rights 761 and 871. It does not confer ownership, permission to execute calls, minting rights, a vault lock or borrowing power.

## Review decisions

Ballet is the sole minting-rights controller: `EWBMintingRightsAuthority.controller()`
and `owner()` are both Ballet (`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`), and the
authority proves that control from the vault contract's own `owner()` reading
(`balletControlsMintingRights()`), never from ERC-721 `ownerOf()`. A deed is
approved for a bound account only by Ballet calling
`approveDeedByController(deedId, tokenId)` on the authority, or by the existing
ERC-1271 envelope whose signer must equal `deedSigner`. Both accounts name the
same Ballet address as their only validation key (`configureDeedRole` accepts
only Ballet and requires the authority's controller to be Ballet), and the two
addresses still must be registered on the same approved authority. A signer or
Ballet can irrevocably disable a role. There is no key rotation on this instance.

The authority verifies a 97-byte envelope consisting of the 32-byte deed ID followed by a 65-byte r, s, v signature on the authority's EIP-712 deedApprovalDigest(deedId, tokenId). The caller must be the pinned authority. Unrelated digests, other accounts, a minted token, or unexpected ownerOf failure cannot use this path. This validation-only account has no execution or withdrawal capability. Never send funds or NFTs to these proxies. The general-purpose holder account remains separate. No production signatures are included.

The deed terms are unchanged: 315 ETH declared face per right (630 ETH combined),
730-day term, one shared 20 WETH facility cap, minimum health factor 2.0, release
only after expiry, with zero WETH debt and a readable zero USDC principal
(`outstandingByLock(lockId)` from the configured recorder; release fails closed),
and no second pledge of the same right.
The bridge draw also requires the bound deed enforced for the exact lock
(`enforcedFor(lockId, now)`), never an enforced deed for another lock.
The Aave capacity reads WETH liquidity as the underlying held by the aToken
contract (`WETH.balanceOf(aWETH)`), capped by available borrows, the 2.0 health
floor, the delegation to the recorder and the remaining facility cap.

## Verification

The offline suite uses actual compiled account logic with canonical 173-byte proxy runtimes and local test keys. Registry address lookup, NFT, vault, debt and price replies are fixtures. The real vault must separately accept a qualifying lock. At Ethereum block 26742609 the oracle returned 4.29 ETH. A simulated 315 ETH per right mapping and 731-day lock (one day of scheduling margin for simulation only) returned a deviation error greater than 5 percent. Both live lock IDs remained zero. No oracle change is proposed.

The existing runtime certificate, approved implementation address, allowlist, and production SHA must each be reviewed independently. No deployment data is emitted by the tests. Live verification is still outstanding.
