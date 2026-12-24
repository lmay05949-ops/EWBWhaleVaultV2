// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "../contracts/EWBMasterCommitment.sol";

interface MasterVm {
    function addr(uint256 privateKey) external returns (address);
    function sign(uint256 privateKey, bytes32 digest)
        external
        returns (uint8 v, bytes32 r, bytes32 s);
    function chainId(uint256 chainId) external;
    function etch(address target, bytes calldata code) external;
    function prank(address sender) external;
    function expectRevert() external;
    function warp(uint256 timestamp) external;
}

contract MasterMockUSDC {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount)
        external
        returns (bool)
    {
        require(allowance[from][msg.sender] >= amount, "allowance");
        require(balanceOf[from] >= amount, "balance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract MasterMockDebt {
    mapping(address => mapping(address => uint256)) public borrowAllowance;

    function setAllowance(address from, address to, uint256 amount) external {
        borrowAllowance[from][to] = amount;
    }
}

contract EWBMasterCommitmentTest {
    MasterVm private constant vm =
        MasterVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant USDC_DEBT =
        0x72E95b8931767C79bA4EeE721354d6E99a61D004;

    EWBMasterCommitment private commitment;
    MasterMockUSDC private usdc;
    address private lender;
    address private funder;
    address private circleAttestor;
    address private owner;
    uint256 private constant LENDER_KEY = 2;
    uint256 private constant CIRCLE_KEY = 3;
    uint256 private constant LIMIT = 1_000_000e6;
    uint256 private EXPIRY;
    bytes32 private constant RIGHTS = keccak256("collective ecosystem lien");
    bytes32 private constant ROYALTY = keccak256("royalty and revenue assignment");
    bytes32 private constant INSURANCE = keccak256("insurance in place");
    bytes32 private constant CIRCLE_REF = keccak256("circle-auth-ref");

    function setUp() public {
        vm.chainId(1);
        EXPIRY = block.timestamp + 730 days;
        lender = vm.addr(LENDER_KEY);
        circleAttestor = vm.addr(CIRCLE_KEY);
        funder = address(0xF00D);

        MasterMockUSDC usdcImpl = new MasterMockUSDC();
        vm.etch(USDC, address(usdcImpl).code);
        usdc = MasterMockUSDC(USDC);
        usdc.mint(funder, LIMIT);
        commitment = new EWBMasterCommitment(
            lender,
            funder,
            address(0),
            circleAttestor
        );
        owner = commitment.BENEFICIARY();
        vm.prank(funder);
        usdc.approve(address(commitment), type(uint256).max);
    }

    function _lenderSignature(uint256 limit, uint256 EXPIRY)
        internal
        returns (bytes memory)
    {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(
            LENDER_KEY,
            commitment.commitmentDigest(limit, EXPIRY)
        );
        return abi.encodePacked(r, s, v);
    }

    function _circleSignature(uint256 amount, bytes32 ref, uint256 EXPIRY)
        internal
        returns (bytes memory)
    {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(
            CIRCLE_KEY,
            commitment.circleAuthDigest(amount, ref, EXPIRY)
        );
        return abi.encodePacked(r, s, v);
    }

    function _setupGate() internal {
        vm.prank(owner);
        commitment.registerPledge(RIGHTS);
        vm.prank(owner);
        commitment.registerRoyaltyAssignment(ROYALTY);
        vm.prank(owner);
        commitment.registerInsurance(INSURANCE, EXPIRY);
        commitment.acceptCreditCommitment(
            LIMIT,
            EXPIRY,
            _lenderSignature(LIMIT, EXPIRY)
        );
        commitment.submitCircleAuthentication(
            LIMIT,
            CIRCLE_REF,
            EXPIRY,
            _circleSignature(LIMIT, CIRCLE_REF, EXPIRY)
        );
    }

    function testGateOpensAfterAllConditions() public {
        _setupGate();
        vm.prank(funder);
        commitment.fundReserve(LIMIT);
        (bool lien, bool royalty, bool credit, bool circleAuth, bool reserve, bool insurance, bool open) =
            commitment.gateStatus(10_000e6);
        require(lien && royalty && credit && circleAuth && reserve && insurance, "condition");
        require(open, "gate closed");
        require(commitment.availableCredit() == LIMIT, "available");
    }

    function testDrawdownPaysOnlyBalletAndRevolvingRepay() public {
        _setupGate();
        vm.prank(funder);
        commitment.fundReserve(LIMIT);
        vm.prank(owner);
        commitment.drawdown(10_000e6);
        require(usdc.balanceOf(owner) == 10_000e6, "owner paid");
        require(usdc.balanceOf(address(commitment)) == LIMIT - 10_000e6, "escrow paid");
        require(commitment.outstanding() == 10_000e6, "outstanding");
        require(commitment.availableCredit() == LIMIT - 10_000e6, "headroom");

        vm.prank(owner);
        usdc.approve(address(commitment), 10_000e6);
        vm.prank(owner);
        commitment.repay(10_000e6);
        require(commitment.outstanding() == 0, "repaid");
        require(commitment.escrowBalance() == LIMIT, "reserve restored");
        require(commitment.availableCredit() == LIMIT - 10_000e6, "authorization consumed");
    }

    function testGateClosedWithoutCircleAuthentication() public {
        vm.prank(owner);
        commitment.registerPledge(RIGHTS);
        vm.prank(owner);
        commitment.registerRoyaltyAssignment(ROYALTY);
        vm.prank(owner);
        commitment.registerInsurance(INSURANCE, EXPIRY);
        commitment.acceptCreditCommitment(
            LIMIT,
            EXPIRY,
            _lenderSignature(LIMIT, EXPIRY)
        );
        (, , , bool circleAuth, , , bool open) = commitment.gateStatus(10_000e6);
        require(!circleAuth && !open, "gate should be closed");
        vm.prank(owner);
        vm.expectRevert();
        commitment.drawdown(10_000e6);
    }

    function testGateClosedWithoutInsurance() public {
        vm.prank(owner);
        commitment.registerPledge(RIGHTS);
        vm.prank(owner);
        commitment.registerRoyaltyAssignment(ROYALTY);
        commitment.acceptCreditCommitment(
            LIMIT,
            EXPIRY,
            _lenderSignature(LIMIT, EXPIRY)
        );
        commitment.submitCircleAuthentication(
            LIMIT,
            CIRCLE_REF,
            EXPIRY,
            _circleSignature(LIMIT, CIRCLE_REF, EXPIRY)
        );
        (, , , , , bool insurance, bool open) = commitment.gateStatus(10_000e6);
        require(!insurance && !open, "insurance gate");
    }

    function testOnlyBeneficiaryCanRegisterAndDraw() public {
        address other = address(0xBEEF);
        vm.prank(other);
        vm.expectRevert();
        commitment.registerPledge(RIGHTS);
        _setupGate();
        vm.prank(other);
        vm.expectRevert();
        commitment.drawdown(10_000e6);
        require(usdc.balanceOf(other) == 0, "no other payee");
    }

    function testWrongLenderSignatureRejected() public {
        vm.prank(owner);
        commitment.registerPledge(RIGHTS);
        vm.prank(owner);
        commitment.registerRoyaltyAssignment(ROYALTY);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(
            CIRCLE_KEY,
            commitment.commitmentDigest(LIMIT, EXPIRY)
        );
        vm.expectRevert();
        commitment.acceptCreditCommitment(
            LIMIT,
            EXPIRY,
            abi.encodePacked(r, s, v)
        );
    }

    function testEscrowReserveCanFundDrawdown() public {
        _setupGate();
        vm.prank(funder);
        commitment.fundReserve(10_000e6);
        require(commitment.escrowBalance() == 10_000e6, "escrow");
        vm.prank(funder);
        usdc.approve(address(commitment), 0);
        require(commitment.verifySettlement(10_000e6), "settlement");
        vm.prank(owner);
        commitment.drawdown(10_000e6);
        require(usdc.balanceOf(owner) == 10_000e6, "paident from escrow");
    }

    function testAllowanceWithoutEscrowCannotOpen() public {
        _setupGate();
        (, , , , bool reserve, , bool open) = commitment.gateStatus(10_000e6);
        require(!reserve && !open, "unfunded gate");
        require(commitment.availableCredit() == 0, "unfunded credit");
    }

    function testSuspensionClosesFundedGate() public {
        _setupGate();
        vm.prank(funder);
        commitment.fundReserve(LIMIT);
        vm.prank(owner);
        commitment.setSuspended(true);
        (, , , , , , bool open) = commitment.gateStatus(10_000e6);
        require(!open && commitment.availableCredit() == 0, "suspended gate");
    }

    function testAaveDelegationVerification() public {
        MasterMockDebt debtImpl = new MasterMockDebt();
        vm.etch(USDC_DEBT, address(debtImpl).code);
        MasterMockDebt debt = MasterMockDebt(USDC_DEBT);
        address delegator = address(0xA11CE);
        debt.setAllowance(delegator, address(commitment), 10_000e6);
        require(commitment.verifyAaveDelegation(delegator, 10_000e6), "delegation");
        require(!commitment.verifyAaveDelegation(delegator, 10_000e6 + 1), "excess");
    }
}
