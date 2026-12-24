// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

// External verifier must independently authenticate lender commitment,
// enforceable security, Circle settlement and funded escrow, and Aave
// collateral capacity. It must reject overlapping funding sources.
// No production verifier is supplied by this prototype.
interface IEWBDualCreditVerifier {
    function verifyIndependentLegs(address beneficiary, uint256 amountPerLeg)
        external view returns (bool circle, bool aave, bool independent);
}

/// @notice Activation-only prototype. No custody, borrowing or payout methods.
contract EWBDualCreditGate {
    uint256 public constant LEG = 80_000e6;
    uint256 public constant LIMIT = 160_000e6;
    address public constant BENEFICIARY = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    IEWBDualCreditVerifier public immutable verifier;
    bool public activationRequested;
    event ActivationRequested(uint256 limit);
    constructor(address verifier_) {
        require(verifier_.code.length != 0, "verifier missing");
        verifier = IEWBDualCreditVerifier(verifier_);
    }
    function checks() public view returns (bool circle, bool aave, bool independent) {
        try verifier.verifyIndependentLegs(BENEFICIARY, LEG)
            returns (bool c, bool a, bool i) {
            return (c, a, i);
        } catch { return (false, false, false); }
    }
    function verifyCircleLeg() external view returns (bool) {
        (bool c,,) = checks(); return c;
    }
    function verifyAaveLeg() external view returns (bool) {
        (,bool a,) = checks(); return a;
    }
    function gateOpen() public view returns (bool) {
        (bool c,bool a,bool i) = checks();
        return activationRequested && c && a && i;
    }
    function activateCreditLine() external {
        require(msg.sender == BENEFICIARY, "beneficiary only");
        (bool c,bool a,bool i) = checks();
        require(c && a && i, "verification incomplete");
        activationRequested = true;
        emit ActivationRequested(LIMIT);
    }
    function activeCreditLimit() external view returns (uint256) {
        return gateOpen() ? LIMIT : 0;
    }
}
