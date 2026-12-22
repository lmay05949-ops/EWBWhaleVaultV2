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

/// @notice Experimental single-certificate facility for the existing three-right deed.
/// The actual funding account must independently supply Aave collateral and accept
/// this facility. No deed value is treated as Aave collateral. No foreclosure or
/// recovery receipt is fabricated. Do not deploy until collection and lender review.
contract EWBDeedAaveFacility is IFinalFacility, ReentrancyGuard {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    uint256 public constant AMOUNT = 10_000e6;
    uint256 public constant CERT = 1;
    uint256 public constant MIN_HF = 1.5e18;

    address public immutable delegator;
    ThreeRightEscrow public issuer;
    bool public accepted;
    bool public drawn;
    bool public closed;
    uint256 public initialScaledDebt;
    bytes32 public defaultRef;

    event IssuerBound(address indexed issuer);
    event FundingAccepted(address indexed delegator);
    event Drawn(address indexed delegator, address indexed recipient, uint256 amount);
    event Repaid(uint256 amount);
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

    // Separate, explicit funded delegator consent. Exact Aave allowance also required.
    // Consent is not a substitute for a reviewed, signed lender/deed agreement.
    function acceptFunding() external {
        require(msg.sender == delegator && address(issuer) != address(0) && !drawn && !closed, "funder");
        require(issuer.active() && issuer.confirmed() && issuer.maturity() > block.timestamp
            && issuer.agreedLimit() >= AMOUNT, "terms");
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

    function draw() external nonReentrant {
        require(msg.sender == BALLET && accepted && !drawn && !closed, "draw unavailable");
        require(issuer.ownerOf(CERT) == address(this) && issuer.confirmed()
            && issuer.rightsEnforcementVerified() && issuer.deedDigest() != bytes32(0)
            && issuer.maturity() > block.timestamp && issuer.agreedLimit() >= AMOUNT, "deed gate");
        _fundingGate();
        IFacilityVariableDebt debt = IFacilityVariableDebt(USDC_DEBT);
        IFacilityUSDC token = IFacilityUSDC(USDC);
        uint256 start = token.balanceOf(address(this));
        uint256 holderStart = token.balanceOf(BALLET);
        drawn = true;
        IDelegateePool(POOL).borrow(USDC, AMOUNT, 2, 0, delegator);
        (, , , , , uint256 hf) = IDelegateePool(POOL).getUserAccountData(delegator);
        initialScaledDebt = debt.scaledBalanceOf(delegator);
        require(hf >= MIN_HF && initialScaledDebt > 0 && debt.balanceOf(delegator) > 0, "post-borrow gate");
        require(token.balanceOf(address(this)) == start + AMOUNT, "borrow receipt");
        require(token.transfer(BALLET, AMOUNT), "payout");
        require(token.balanceOf(BALLET) == holderStart + AMOUNT && token.balanceOf(address(this)) == start, "payout delta");
        emit Drawn(delegator, BALLET, AMOUNT);
    }

    function _fundingGate() private view {
        IFacilityVariableDebt debt = IFacilityVariableDebt(USDC_DEBT);
        (uint256 collateral, uint256 totalDebt, , , , uint256 hf) = IDelegateePool(POOL).getUserAccountData(delegator);
        require(collateral > 0 && totalDebt == 0 && hf >= MIN_HF, "funded collateral required");
        require(debt.scaledBalanceOf(delegator) == 0 && debt.balanceOf(delegator) == 0, "existing debt");
        require(debt.borrowAllowance(delegator, address(this)) == AMOUNT, "exact delegation required");
    }

    function liveDebt() public view returns (uint256) {
        return drawn ? IFacilityVariableDebt(USDC_DEBT).balanceOf(delegator) : 0;
    }

    // Interest accrual keeps scaled debt unchanged. Any external repayment,
    // liquidation or additional borrow changes it: HOLD rather than claim settlement.
    // Full repayment only; external changes require independent reconciliation.
    function repayInFull(uint256 maximum) external nonReentrant {
        require(drawn && !closed && IFacilityVariableDebt(USDC_DEBT).scaledBalanceOf(delegator) == initialScaledDebt,
            "debt attribution changed");
        uint256 amount = liveDebt();
        require(amount > 0 && amount <= maximum, "repayment amount");
        IFacilityUSDC token = IFacilityUSDC(USDC);
        uint256 start = token.balanceOf(address(this));
        require(token.transferFrom(msg.sender, address(this), amount), "fund repayment");
        require(token.balanceOf(address(this)) == start + amount, "repayment receipt");
        require(token.approve(POOL, amount), "approval");
        uint256 paid = IDelegateePool(POOL).repay(USDC, amount, 2, delegator);
        require(paid == amount && liveDebt() == 0 && IFacilityVariableDebt(USDC_DEBT).scaledBalanceOf(delegator) == 0,
            "not fully repaid");
        require(token.approve(POOL, 0) && token.balanceOf(address(this)) == start, "repayment residual");
        closed = true;
        issuer.transferFrom(address(this), BALLET, CERT);
        emit Repaid(paid);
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
        require(IFacilityVariableDebt(USDC_DEBT).scaledBalanceOf(delegator) == initialScaledDebt, "debt attribution changed");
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
