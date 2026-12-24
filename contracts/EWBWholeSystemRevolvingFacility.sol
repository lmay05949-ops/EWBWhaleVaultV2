// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IRevolvingUSDC {
    function balanceOf(address) external view returns (uint256);
    function allowance(address,address) external view returns (uint256);
    function transferFrom(address,address,uint256) external returns (bool);
}

/// @notice Prototype private funded facility, compatible with EWBWholeSystemCreditGate.
/// @dev Annex hashes record lender acceptance, not proof of title or enforceability.
/// No Aave borrowing, custody of NFTs, or automatic legal lien is implemented.
contract EWBWholeSystemRevolvingFacility {
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant BENEFICIARY = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant MAX_LIMIT = 500_000e6;
    address public immutable funder;
    bytes32 public immutable assetScheduleHash;
    bytes32 public immutable signedAnnexHash;
    uint256 public immutable expiresAt;
    uint256 public approvedLimit;
    uint256 public outstanding;
    bool public active;
    bool public accepted;
    uint256 private entered = 1;
    event Accepted(uint256 limit);
    event Suspended();
    event Drawn(uint256 amount, uint256 outstanding);
    event Repaid(address indexed payer, uint256 amount, uint256 outstanding);
    modifier guard() {
        require(entered == 1, "reentrancy");
        entered = 2;
        _;
        entered = 1;
    }
    constructor(address funder_, bytes32 schedule_, bytes32 annex_, uint256 expiry_) {
        require(block.chainid == 1 && funder_ != address(0) && funder_ != BENEFICIARY, "configuration");
        require(schedule_ != bytes32(0) && annex_ != bytes32(0) && expiry_ > block.timestamp, "annex");
        funder = funder_;
        assetScheduleHash = schedule_;
        signedAnnexHash = annex_;
        expiresAt = expiry_;
    }
    // Independent funding counterparty must explicitly accept the identified annex.
    function accept(uint256 limit) external {
        require(msg.sender == funder && !accepted && block.timestamp < expiresAt, "acceptance");
        require(limit != 0 && limit <= MAX_LIMIT, "limit");
        accepted = true;
        active = true;
        approvedLimit = limit;
        emit Accepted(limit);
    }
    function suspend() external {
        require(msg.sender == funder || msg.sender == BENEFICIARY, "authority");
        active = false;
        emit Suspended();
    }
    function creditState() external view returns (bool,bytes32,uint256,uint256,uint256) {
        return (active,signedAnnexHash,expiresAt,approvedLimit,outstanding);
    }
    function available() public view returns (uint256 n) {
        if (!active || block.timestamp >= expiresAt || outstanding >= approvedLimit) return 0;
        n = approvedLimit - outstanding;
        uint256 b = IRevolvingUSDC(USDC).balanceOf(funder);
        uint256 a = IRevolvingUSDC(USDC).allowance(funder,address(this));
        if (b < n) n = b;
        if (a < n) n = a;
    }
    function drawdown(uint256 amount) external guard {
        require(msg.sender == BENEFICIARY && amount != 0 && amount <= available(), "draw denied");
        outstanding += amount;
        require(IRevolvingUSDC(USDC).transferFrom(funder,BENEFICIARY,amount), "transfer");
        emit Drawn(amount,outstanding);
    }
    // Principal-only prototype. No interest or fees; requires separately agreed terms.
    // Repayment remains possible after suspension or expiry.
    function repay(uint256 amount) external guard {
        require(amount != 0 && amount <= outstanding, "repay amount");
        outstanding -= amount;
        require(IRevolvingUSDC(USDC).transferFrom(msg.sender,funder,amount), "transfer");
        emit Repaid(msg.sender,amount,outstanding);
    }
}
