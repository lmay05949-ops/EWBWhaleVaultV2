// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./EWBWhaleVaultLifecycle.sol";
import "./EWBFloorOracleFresh.sol";

/// Read-only collective gate. No mint, custody, financing or transfer.
contract EWBCollectiveLockGate {
    EWBWhaleVaultLifecycle public immutable vault;
    EWBFloorOracleFresh public immutable oracle;
    address public constant FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    uint256 public constant FACE = 652 ether;
    constructor(address v) {
        require(block.chainid == 1 && v.code.length != 0, "vault");
        vault = EWBWhaleVaultLifecycle(v);
        address vaultOracle = vault.oracle();
        require(vaultOracle.code.length != 0, "oracle");
        oracle = EWBFloorOracleFresh(vaultOracle);
        require(oracle.ethUsdFeed() == FEED, "feed");
    }
    function confirmed() public view returns (bool) {
        if (oracle.getTierFloorETH(0) != 315 ether || oracle.getTierFloorETH(1) != 22 ether) return false;
        if (oracle.getETHUSDPrice() == 0) return false;
        return _right(9332,315 ether) && _right(9246,315 ether) && _right(8949,22 ether);
    }
    function _right(uint256 id,uint256 face) private view returns(bool) {
        uint256 lockId = vault.tokenIdToLockId(id);
        if (lockId == 0 || !vault.isMintingRightLocked(id)) return false;
        if (vault.stateOf(lockId) != EWBWhaleVaultLifecycle.State.Bound) return false;
        (uint256[] memory ids,uint256 recorded,,uint256 start,uint256 end,bool active,) = vault.getLock(lockId);
        if (!active || ids.length != 1 || ids[0] != id || recorded != face || start == 0 || end != start + 730 days || block.timestamp >= end) return false;
        address account = vault.tokenAccount(id);
        if (account.code.length == 0 || account.balance < face) return false;
        return IAccountLienLifecycle(account).lienController() == address(vault) && IAccountLienLifecycle(account).lienETH() >= face;
    }
    function confirmedFaceUSD() external view returns(uint256) {
        require(confirmed(), "collective not locked");
        return FACE * oracle.getETHUSDPrice() / 1 ether;
    }
}
