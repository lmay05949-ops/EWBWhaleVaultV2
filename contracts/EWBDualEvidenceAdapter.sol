// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @notice Evidence registry, not a Circle API client or independent proof of funds.
/// Trusted independent reviewers must verify actual settlement, legal security,
/// lender authorization and non-overlapping funding before recording evidence.
contract EWBDualEvidenceAdapter {
    uint256 public constant LEG = 80_000e6;
    address public immutable circleReviewer;
    address public immutable independenceReviewer;
    address public immutable beneficiary;
    address public immutable master;
    address public immutable delegator;
    bytes32 public circleEvidence;
    bytes32 public independenceEvidence;
    uint256 public circleExpiry;
    uint256 public independenceExpiry;
    bytes32 public reviewedCircleEvidence;
    event CircleEvidenceRecorded(bytes32 indexed evidence,uint256 expiry);
    event IndependenceEvidenceRecorded(bytes32 indexed evidence,bytes32 indexed circleRef,uint256 expiry);
    constructor(address c,address i,address b,address m,address d) {
        require(block.chainid == 1,"chain");
        require(c != address(0) && i != address(0) && c != i && b != address(0) && m.code.length != 0 && d != address(0),"configuration");
        require(c != b && i != b && c != d && i != d,"reviewer conflict");
        circleReviewer=c; independenceReviewer=i; beneficiary=b; master=m; delegator=d;
    }
    function recordCircleEvidence(bytes32 ref,uint256 expiry) external {
        require(msg.sender == circleReviewer,"reviewer");
        require(ref != bytes32(0) && expiry > block.timestamp && expiry <= block.timestamp+1 days,"evidence");
        circleEvidence=ref; circleExpiry=expiry;
        // Any update invalidates previous independent review.
        independenceEvidence=bytes32(0); independenceExpiry=0; reviewedCircleEvidence=bytes32(0);
        emit CircleEvidenceRecorded(ref,expiry);
    }
    function recordIndependenceEvidence(bytes32 ref,bytes32 circleRef,uint256 expiry) external {
        require(msg.sender == independenceReviewer,"reviewer");
        require(circleRef != bytes32(0) && circleRef == circleEvidence && circleExpiry > block.timestamp,"circle evidence");
        require(ref != bytes32(0) && expiry > block.timestamp && expiry <= circleExpiry,"evidence");
        independenceEvidence=ref; independenceExpiry=expiry; reviewedCircleEvidence=circleRef;
        emit IndependenceEvidenceRecorded(ref,circleRef,expiry);
    }
    function revoke() external {
        require(msg.sender == circleReviewer || msg.sender == independenceReviewer,"reviewer");
        circleExpiry=0; independenceExpiry=0;
    }
    function verify(address b,address m,address d,uint256 amount) external view returns(bool circleAuthenticated,bool independent) {
        if(b != beneficiary || m != master || d != delegator || amount != LEG) return(false,false);
        circleAuthenticated=circleEvidence != bytes32(0) && block.timestamp < circleExpiry;
        independent=circleAuthenticated && independenceEvidence != bytes32(0) && reviewedCircleEvidence == circleEvidence && block.timestamp < independenceExpiry;
    }
}
