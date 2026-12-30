# Unminted deed role candidate

Financial HOLD. No mainnet approval, deployment or signing. The original EWBTokenBoundAccount source is unchanged. The separate EWBUnmintedDeedAccount runtime is NOT covered by its certificate. Never replace its hash based solely on a local build.

This candidate is scoped to Ethereum mainnet and unminted EWB rights 761 and 871. It does not confer ownership, permission to execute calls, minting rights, a vault lock or borrowing power.

## Review decisions

Ballet is the configurator. Each account has a separate, initially unset EOA validation key. Both account addresses must already be registered on the same authority. The keys must differ from one another and from Ballet. Different addresses alone cannot establish independent beneficial control. No live keys have been nominated. A signer or Ballet can irrevocably disable a role. There is no key rotation on this instance. Confirm custody, revocation consequences and recovery arrangements before any deployment.

The authority verifies a 97-byte envelope consisting of the 32-byte deed ID followed by a 65-byte r, s, v signature on the authority's EIP-712 deedApprovalDigest(deedId, tokenId). The caller must be the pinned authority. Unrelated digests, other accounts, a minted token, or unexpected ownerOf failure cannot use this path. This validation-only account has no execution or withdrawal capability. Never send funds or NFTs to these proxies. The general-purpose holder account remains separate. No production signatures are included.

## Verification

The offline suite uses actual compiled account logic with canonical 173-byte proxy runtimes and local test keys. Registry address lookup, NFT, vault, debt and price replies are fixtures. The real vault must separately accept a qualifying lock. At Ethereum block 26742609 the oracle returned 4.29 ETH. A simulated 315 ETH per right mapping and 731-day lock (one day of scheduling margin for simulation only) returned a deviation error greater than 5 percent. Both live lock IDs remained zero. No oracle change is proposed.

The existing runtime certificate, approved implementation address, allowlist, and production SHA must each be reviewed independently. No deployment data is emitted by the tests. Live verification is still outstanding.
