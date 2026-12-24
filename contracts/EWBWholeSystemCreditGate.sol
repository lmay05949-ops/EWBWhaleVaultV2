// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IWholeSystemFacility {
    // Must be implemented by an independently reviewed, enforceable facility.
    function creditState() external view returns (
        bool active, bytes32 signedAnnexHash, uint256 expiresAt,
        uint256 approvedLimit, uint256 outstanding
    );
}
interface IWholeSystemUSDC {
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
}

/// @notice Read-only readiness gate; not a lender, pledge registry or drawdown executor.
/// @dev Facility and funder must be independently authenticated before deployment.
/// An owner assertion or document hash alone does not establish legal security.
contract EWBWholeSystemCreditGate {
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant BENEFICIARY = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant PROPOSED_CAP = 500_000e6;
    address public immutable facility;
    address public immutable funder;

    constructor(address facility_, address funder_) {
        require(block.chainid == 1 && facility_.code.length != 0 && funder_ != address(0), "configuration");
        facility = facility_;
        funder = funder_;
    }

    /// @return capacity Indicative funded headroom, not an authorization to transfer.
    function available() public view returns (uint256 capacity) {
        try IWholeSystemFacility(facility).creditState() returns (
            bool active, bytes32 annex, uint256 expiry, uint256 limit, uint256 debt
        ) {
            if (!active || annex == bytes32(0) || expiry <= block.timestamp) return 0;
            if (limit > PROPOSED_CAP) limit = PROPOSED_CAP;
            if (debt >= limit) return 0;
            capacity = limit - debt;
        } catch { return 0; }
        try IWholeSystemUSDC(USDC).balanceOf(funder) returns (uint256 balance) {
            if (balance < capacity) capacity = balance;
        } catch { return 0; }
        try IWholeSystemUSDC(USDC).allowance(funder, facility) returns (uint256 approved) {
            if (approved < capacity) capacity = approved;
        } catch { return 0; }
    }

    function fundedHeadroom(uint256 amount) external view returns (bool) {
        return amount != 0 && available() >= amount;
    }
}
