// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IDualMaster {
    function BENEFICIARY() external view returns(address);
    function funder() external view returns(address);
    function lender() external view returns(address);
    function aaveDelegator() external view returns(address);
    function gateStatus(uint256 amount) external view returns(bool,bool,bool,bool,bool,bool,bool);
}
interface IDualPool {
    function getUserAccountData(address user) external view returns(uint256,uint256,uint256,uint256,uint256,uint256);
}
interface IDualDebt {
    function borrowAllowance(address from,address to) external view returns(uint256);
}
interface IDualFeed {
    function latestRoundData() external view returns(uint80,int256,uint256,uint256,uint80);
    function decimals() external view returns(uint8);
}
interface IDualIndependentEvidence {
    // Production implementation must verify legal security, actual Circle
    // authentication, and independent funding provenance, not owner assertions.
    function verify(address beneficiary,address master,address delegator,uint256 leg)
        external view returns(bool circleAuthenticated,bool independent);
}
/// @notice Read-only prototype. No lending, approvals or token transfers.
/// @dev External evidence adapter is mandatory and not implemented here.
/// Aave account capacity is indicative, not a guaranteed loan commitment.
contract EWBDualCreditVerifier {
    address constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    uint256 constant LEG = 80_000e6;
    IDualMaster public immutable master;
    IDualIndependentEvidence public immutable evidence;
    IDualFeed public immutable usdcUsdFeed;
    address public immutable delegator;
    address public immutable authorizedAdapter;
    constructor(address m,address e,address feed,address d,address adapter) {
        require(block.chainid == 1, "chain");
        require(m.code.length != 0 && e.code.length != 0 && feed.code.length != 0 && adapter.code.length != 0 && d != address(0), "configuration");
        master = IDualMaster(m);
        evidence = IDualIndependentEvidence(e);
        usdcUsdFeed = IDualFeed(feed);
        delegator = d;
        authorizedAdapter = adapter;
    }
    function verifyIndependentLegs(address beneficiary,uint256 amountPerLeg)
        external view returns(bool circle,bool aave,bool independent) {
        try this.inspect(beneficiary,amountPerLeg) returns(bool c,bool a,bool i) {
            return(c,a,i);
        } catch { return(false,false,false); }
    }
    function inspect(address beneficiary,uint256 amount) external view returns(bool circle,bool aave,bool independent) {
        if(amount != LEG || beneficiary != master.BENEFICIARY() || master.aaveDelegator() != address(0)) return(false,false,false);
        if(delegator == master.funder() || delegator == beneficiary) return(false,false,false);
        (,,,,,,bool escrowOpen) = master.gateStatus(amount);
        (bool authenticated,bool separate) = evidence.verify(beneficiary,address(master),delegator,amount);
        circle = escrowOpen && authenticated;
        independent = separate;
        (,int256 price,,uint256 updatedAt,) = usdcUsdFeed.latestRoundData();
        if(price <= 0 || updatedAt == 0 || updatedAt > block.timestamp || block.timestamp-updatedAt > 3600 || usdcUsdFeed.decimals()!=8) return(circle,false,independent);
        // Aave V3 Ethereum account base currency uses 8 decimals.
        uint256 requiredBase = (amount * uint256(price) + 999999)/1e6;
        (,,uint256 available,,,uint256 health) = IDualPool(POOL).getUserAccountData(delegator);
        aave = available >= requiredBase && health >= 15e17 &&
            IDualDebt(DEBT).borrowAllowance(delegator,authorizedAdapter) >= amount;
    }
}
