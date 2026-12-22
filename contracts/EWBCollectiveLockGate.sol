// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./EWBWhaleVaultFresh.sol";
import "./EWBFloorOracleFresh.sol";

/// Read-only collective gate on the original minting-rights vault
/// (`EWBWhaleVaultFresh`), not the native-ETH-backed lifecycle vault.
/// It confirms one collective lock containing rights 9332, 9246 and 8949:
/// 652 ETH face, locked for 730 days from the lock timestamp, the rights'
/// minting locks set, the lock active and bound and not liquidated, and the
/// fresh oracle floors in range. No mint, custody, financing, native-ETH lien
/// or transfer is performed here.
contract EWBCollectiveLockGate {
    EWBWhaleVaultFresh public immutable vault;
    EWBFloorOracleFresh public immutable oracle;
    address public constant FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    uint256 public constant FACE = 652 ether;
    uint256 public constant TERM = 730 days;
    uint256 public constant FACE_9332 = 315 ether;
    uint256 public constant FACE_9246 = 315 ether;
    uint256 public constant FACE_8949 = 22 ether;

    constructor(address v) {
        require(block.chainid == 1 && v.code.length != 0, "vault");
        vault = EWBWhaleVaultFresh(v);
        address vaultOracle = vault.oracle();
        require(vaultOracle.code.length != 0, "oracle");
        oracle = EWBFloorOracleFresh(vaultOracle);
        require(oracle.ethUsdFeed() == FEED, "feed");
    }

    // Legacy vault only records a lock and checks WETH at binding. It does not
    // enforce deed rights at the collection. Never certify it for rights lending.
    function rightsEnforcementVerified() public pure returns (bool) {
        return false;
    }

    function confirmed() public view returns (bool) {
        if (!rightsEnforcementVerified()) return false;
        if (oracle.getTierFloorETH(0) != FACE_9332 || oracle.getTierFloorETH(1) != FACE_8949) {
            return false;
        }
        if (oracle.getETHUSDPrice() == 0) return false;

        uint256 lockId = vault.tokenIdToLockId(9332);
        if (lockId == 0) return false;
        if (vault.tokenIdToLockId(9246) != lockId || vault.tokenIdToLockId(8949) != lockId) {
            return false;
        }
        if (
            !vault.isMintingRightLocked(9332) || !vault.isMintingRightLocked(9246)
                || !vault.isMintingRightLocked(8949)
        ) return false;

        (uint256[] memory ids, uint256 faceETH,, uint256 lockedAt, uint256 expiresAt, bool active,) =
            vault.getLock(lockId);
        if (!active || !vault.lockBound(lockId) || vault.lockLiquidated(lockId)) return false;
        if (ids.length != 3 || ids[0] != 9332 || ids[1] != 9246 || ids[2] != 8949) return false;
        if (faceETH != FACE || faceETH != FACE_9332 + FACE_9246 + FACE_8949) return false;
        if (lockedAt == 0 || expiresAt != lockedAt + TERM) return false;
        if (block.timestamp >= expiresAt) return false;
        return true;
    }

    function confirmedFaceUSD() external view returns (uint256) {
        require(confirmed(), "collective not locked");
        return FACE * oracle.getETHUSDPrice() / 1 ether;
    }
}
