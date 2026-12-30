// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @notice Test double for the bridge's deed gate. Answers the four fields the
///         gate reads (enforced, enforcedFor, vault, deedHash) with settable
///         values. whaleLockId 0 leaves the mock accepting any lock (the
///         fixtures that finance several locks); a set id binds it exactly.
contract DeedGateMock {
    address public vault;
    bytes32 public deedHash = bytes32(uint256(1));
    bool public enforcedNow = true;
    uint256 public whaleLockId;

    function setVault(address vault_) external {
        vault = vault_;
    }

    function setDeedHash(bytes32 deedHash_) external {
        deedHash = deedHash_;
    }

    function setEnforced(bool enforced_) external {
        enforcedNow = enforced_;
    }

    function setWhaleLockId(uint256 lockId_) external {
        whaleLockId = lockId_;
    }

    function enforced(uint256) external view returns (bool) {
        return enforcedNow;
    }

    function enforcedFor(uint256 lockId, uint256) external view returns (bool) {
        return enforcedNow && (whaleLockId == 0 || whaleLockId == lockId);
    }
}
