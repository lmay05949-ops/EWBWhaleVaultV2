// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "./ThreeRightEscrow.sol";
import "../EWBDrawdownDelegatee.sol";

interface IFacilityUSDC is IDelegateeToken {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}
interface IFacilityVariableDebt is IDelegateeDebtToken {
    function scaledBalanceOf(address account) external view returns (uint256);
}

/// @notice Experimental single-certificate revolving facility for the existing three-right deed.
/// The actual funding account must independently supply Aave collateral and accept
/// this facility. No deed value is treated as Aave collateral. No foreclosure or
/// recovery receipt is fabricated. Do not deploy until collection and lender review.
contract EWBDeedAaveFacility is IFinalFacility, ReentrancyGuard {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    uint256 public constant CREDIT_LIMIT = 400_000e6;
    uint256 public constant FIRST_DRAW = 10_000e6;
    uint256 public constant FACILITY_TERM = 365 days;
    uint256 public constant CERT = 1;
    uint256 public constant MIN_HF = 1.5e18;

    address public immutable delegator;
    ThreeRightEscrow public issuer;
    bool public accepted;
    bool public drawn;
    bool public closed;
    uint256 public trackedScaledDebt;
    uint256 public drawCount;
    uint256 public cumulativeDrawn;
    bytes32 public defaultRef;

    event IssuerBound(address indexed issuer);
    event FundingAccepted(address indexed delegator);
    event Drawn(address indexed delegator, address indexed recipient, uint256 amount);
    event Repaid(uint256 amount);
    event FacilityClosed();
    event DefaultFlagged(bytes32 indexed ref);
    event Cancelled();

    constructor(address delegator_) {
        require(block.chainid == 1 && msg.sender == BALLET, "owner/chain");
        require(delegator_ != address(0) && delegator_ != BALLET && delegator_ != address(this), "distinct funder");
        delegator = delegator_;
    }

    // Deploy facility first, then unchanged deed escrow with this facility as
    // both facility and custody. Bind once before lockAndMint.
    function bindIssuer(ThreeRightEscrow candidate) external {
        require(msg.sender == BALLET && address(issuer) == address(0), "owner/bound");
        require(address(candidate).code.length != 0 && address(candidate.facility()) == address(this)
            && candidate.custody() == address(this) && candidate.BALLET() == BALLET
            && candidate.CERT() == CERT && candidate.FACE() == 652 ether
            && candidate.TERM() == 730 days && !candidate.active() && candidate.lockedAt() == 0, "issuer mismatch");
        uint256[3] memory ids = candidate.ids();
        require(ids[0] == 9332 && ids[1] == 9246 && ids[2] == 8949, "deed mismatch");
        issuer = candidate;
        emit IssuerBound(address(candidate));
    }

    // Separate, explicit funded delegator consent. Bounded, sufficient Aave allowance also required.
    // Consent is not a substitute for a reviewed, signed lender/deed agreement.
    function acceptFunding() external {
        require(msg.sender == delegator && address(issuer) != address(0) && !drawn && !closed, "funder");
        require(issuer.active() && issuer.confirmed() && issuer.maturity() > block.timestamp
            && issuer.maturity() == issuer.lockedAt() + FACILITY_TERM
            && issuer.agreedLimit() >= CREDIT_LIMIT && !accepted, "terms");
        accepted = true;
        emit FundingAccepted(delegator);
    }

    function onERC721Received(address, address from, uint256 id, bytes calldata)
        external view returns (bytes4)
    {
        require(msg.sender == address(issuer) && from == BALLET && id == CERT && accepted && !closed && !drawn,
            "unexpected certificate");
        return this.onERC721Received.selector;
    }

    /// @notice Nominal next-loan ceiling only, zero while any loan is outstanding; collateral, delegation and lender consent
    /// may reduce available credit. Accrued interest counts against the cap.
    function nominalHeadroom() external view returns (uint256) {
        if (closed || !accepted || block.timestamp >= issuer.maturity() || defaultRef != bytes32(0)) return 0;
        if (drawn && (trackedScaledDebt != 0 || liveDebt() != 0
            || IFacilityVariableDebt(USDC_DEBT).scaledBalanceOf(delegator) != 0)) return 0;
        return CREDIT_LIMIT;
    }

    function draw(uint256 amount) external nonReentrant {
        require(msg.sender == BALLET && accepted && !closed && defaultRef == bytes32(0), "draw unavailable");
        require(amount > 0 && (drawn || amount == FIRST_DRAW), "first draw or amount");
        require(issuer.ownerOf(CERT) == address(this) && issuer.confirmed()
            && issuer.rightsEnforcementVerified() && issuer.deedDigest() != bytes32(0)
            && issuer.maturity() > block.timestamp && issuer.agreedLimit() >= CREDIT_LIMIT, "deed gate");
        _fundingGate(amount);
        _borrowAndPay(amount);
    }

    function _borrowAndPay(uint256 amount) private {
        IFacilityVariableDebt debt = IFacilityVariableDebt(USDC_DEBT);
        IFacilityUSDC token = IFacilityUSDC(USDC);
        uint256 start = token.balanceOf(address(this));
        uint256 holderStart = token.balanceOf(BALLET);
        drawn = true;
        IDelegateePool(POOL).borrow(USDC, amount, 2, 0, delegator);
        (, , , , , uint256 hf) = IDelegateePool(POOL).getUserAccountData(delegator);
        uint256 scaled = debt.scaledBalanceOf(delegator);
        uint256 owed = debt.balanceOf(delegator);
        require(hf >= MIN_HF && scaled > trackedScaledDebt && owed > 0 && owed <= CREDIT_LIMIT, "post-borrow gate");
        trackedScaledDebt = scaled;
        ++drawCount;
        cumulativeDrawn += amount;
        require(token.balanceOf(address(this)) == start + amount, "borrow receipt");
        require(token.transfer(BALLET, amount), "payout");
        require(token.balanceOf(BALLET) == holderStart + amount && token.balanceOf(address(this)) == start, "payout delta");
        // A normal draw must leave the underlying deed rights owned by Ballet and still encumbered.
        // Only the separate facility certificate is kept in EWB custody; no deed NFT is sent to Aave.
        require(issuer.ownerOf(CERT) == address(this) && issuer.rightsEnforcementVerified(), "deed changed during draw");
        emit Drawn(delegator, BALLET, amount);
    }

    function _fundingGate(uint256 amount) private view {
        IFacilityVariableDebt debt = IFacilityVariableDebt(USDC_DEBT);
        (uint256 collateral, uint256 totalDebt, , , , uint256 hf) = IDelegateePool(POOL).getUserAccountData(delegator);
        require(collateral > 0 && hf >= MIN_HF, "funded collateral required");
        require(debt.scaledBalanceOf(delegator) == trackedScaledDebt, "debt attribution changed");
        uint256 owed = debt.balanceOf(delegator);
        require(trackedScaledDebt == 0 && owed == 0 && totalDebt == 0, "prior loan unsettled");
        require(amount <= CREDIT_LIMIT, "credit limit");
        uint256 allowance = debt.borrowAllowance(delegator, address(this));
        require(allowance >= amount && allowance <= CREDIT_LIMIT, "bounded delegation required");
    }

    function liveDebt() public view returns (uint256) {
        return drawn ? IFacilityVariableDebt(USDC_DEBT).balanceOf(delegator) : 0;
    }

    // Only facility-mediated repayments update the tracked scaled balance.
    // External changes require independent reconciliation rather than false settlement.
    function repay(uint256 maximum) external nonReentrant {
        require(drawn && !closed && maximum > 0, "repayment unavailable");
        IFacilityVariableDebt debt = IFacilityVariableDebt(USDC_DEBT);
        require(debt.scaledBalanceOf(delegator) == trackedScaledDebt, "debt attribution changed");
        uint256 amount = liveDebt();
        require(amount > 0, "nothing owed");
        if (amount > maximum) amount = maximum;
        IFacilityUSDC token = IFacilityUSDC(USDC);
        uint256 start = token.balanceOf(address(this));
        require(token.transferFrom(msg.sender, address(this), amount), "fund repayment");
        require(token.balanceOf(address(this)) == start + amount, "repayment receipt");
        require(token.approve(POOL, amount), "approval");
        uint256 paid = IDelegateePool(POOL).repay(USDC, amount, 2, delegator);
        uint256 scaled = debt.scaledBalanceOf(delegator);
        require(paid > 0 && paid <= amount && scaled < trackedScaledDebt, "repayment not verified");
        trackedScaledDebt = scaled;
        require(token.approve(POOL, 0), "reset approval");
        if (paid < amount) require(token.transfer(msg.sender, amount - paid), "refund");
        require(token.balanceOf(address(this)) == start, "repayment residual");
        emit Repaid(paid);
    }

    // A fully settled zero balance is not permanent closure: it merely permits a new sequential draw
    // during the term. Explicit closure returns certificate custody only;
    // the original 730-day escrow release policy still applies.
    function closeFacility() external nonReentrant {
        require(msg.sender == BALLET && drawn && !closed, "closure unavailable");
        require(trackedScaledDebt == 0 && liveDebt() == 0
            && IFacilityVariableDebt(USDC_DEBT).scaledBalanceOf(delegator) == 0, "unsettled");
        closed = true;
        issuer.transferFrom(address(this), BALLET, CERT);
        emit FacilityClosed();
    }

    function cancelUndrawn() external nonReentrant {
        require(msg.sender == BALLET && address(issuer) != address(0) && issuer.active() && !drawn && !closed, "cancel");
        closed = true;
        if (issuer.ownerOf(CERT) == address(this)) issuer.transferFrom(address(this), BALLET, CERT);
        emit Cancelled();
    }

    function flagDefault() external nonReentrant {
        require(msg.sender == delegator && drawn && !closed && defaultRef == bytes32(0)
            && block.timestamp > issuer.maturity() && liveDebt() > 0, "not overdue");
        require(IFacilityVariableDebt(USDC_DEBT).scaledBalanceOf(delegator) == trackedScaledDebt, "debt attribution changed");
        defaultRef = keccak256(abi.encode(block.chainid, address(this), address(issuer), CERT, delegator, issuer.maturity()));
        issuer.recordDefault();
        emit DefaultFlagged(defaultRef);
    }

    function _scope(address issuer_, uint256 id) private view {
        require(address(issuer) != address(0) && issuer_ == address(issuer) && id == CERT, "wrong certificate");
    }

    function terms(address issuer_, uint256 id) external view override
        returns (address escrow, address currency, bool permanentlyClosed, uint256 due)
    {
        _scope(issuer_, id);
        return (address(this), USDC, closed, liveDebt());
    }

    function defaultStatus(address issuer_, uint256 id) external view override
        returns (bytes32 ref, uint256 maturity, bool inDefault, bool writtenOff)
    {
        _scope(issuer_, id);
        return (defaultRef, issuer.maturity(), defaultRef != bytes32(0), false);
    }

    function settlementVerified(address issuer_, uint256 id) external view override returns (bool) {
        _scope(issuer_, id);
        return closed && liveDebt() == 0;
    }

    function recoveryProof(address issuer_, uint256 id, bytes32) external view override
        returns (bytes32, uint256, address, uint256, uint256, uint256)
    {
        _scope(issuer_, id);
        // No actual sale/receipt provider has been connected. Never invent proceeds.
        revert("Recovery provider not implemented");
    }
}
