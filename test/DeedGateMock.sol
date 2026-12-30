// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @notice Test double for the bridge's deed gate. Answers the three fields the
///         gate reads (enforced, vault, deedHash) with settable values.
contract DeedGateMock {
    address public vault;
    bytes32 public deedHash = bytes32(uint256(1));
    bool public enforcedNow = true;

    function setVault(address vault_) external {
        vault = vault_;
    }

    function setDeedHash(bytes32 deedHash_) external {
        deedHash = deedHash_;
    }

    function setEnforced(bool enforced_) external {
        enforcedNow = enforced_;
    }

    function enforced(uint256) external view returns (bool) {
        return enforcedNow;
    }
}
