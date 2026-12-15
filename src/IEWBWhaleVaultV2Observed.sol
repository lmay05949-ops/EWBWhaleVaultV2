// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * @title IEWBWhaleVaultV2Observed
 * @notice RECONSTRUCTION of the observed interface at
 *         0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08 — not the original source.
 *
 * @dev What is confirmed, and what is not:
 *
 *      16 of the 52 dispatcher selectors are named (see ../SELECTORS.md):
 *      owner(), oracle(), paused(), pause(), unpause(), pausedAt(),
 *      MAX_PAUSE_DURATION(), PRECISION(), lockCount(), lockTiers(),
 *      getLock(uint256), tokenTiers(uint256), setTokenTiers(uint256[],uint8[]),
 *      lockMintingRights(uint256[],string,uint256),
 *      unlockMintingRights(uint256), setOracle(address).
 *
 *      Errors and events below are the verified 0x7048… interface's, as the ABI
 *      returns them — the target's own set is not yet read. Mutability and return
 *      types for pausedAt(), MAX_PAUSE_DURATION() and PRECISION() come from
 *      their names and are placeholders, not decoded from the code.
 */
interface IEWBWhaleVaultV2Observed {
    error ExpiryInPast();
    error LockNotActive();
    error NotOwner();
    error OnlyDeltaNeutralVault();
    error TierNotAssigned(uint256 tokenId);
    error TiersAlreadyLocked();
    error TokenIdAlreadyLocked(uint256 tokenId);

    event CreditBridgeCallFailed(uint256 indexed lockId, string reason);
    event CreditBridgeSet(address bridge);
    event LockRevalued(
        uint256 indexed lockId,
        uint256 oldETH,
        uint256 newETH,
        uint256 oldUSD,
        uint256 newUSD
    );
    event MintingRightsLocked(
        uint256 indexed lockId,
        uint256[] tokenIds,
        uint256 faceValueETH,
        uint256 faceValueUSD,
        string purpose,
        uint256 expiresAt
    );

    function owner() external view returns (address);
    function oracle() external view returns (address);
    function paused() external view returns (bool);
    function lockTiers() external view returns (bool);
    function getLock(uint256 lockId) external view returns (bytes memory);
    function lockCount() external view returns (uint256);
    function tokenTiers(uint256 tokenId) external view returns (uint8, bool);

    function pause() external;
    function unpause() external;
    function setOracle(address newOracle) external;
    function setTokenTiers(uint256[] calldata tokenIds, uint8[] calldata tiers) external;
    function unlockMintingRights(uint256 lockId) external;
    function lockMintingRights(
        uint256[] calldata tokenIds,
        string calldata memo,
        uint256 expiry
    ) external;
}
