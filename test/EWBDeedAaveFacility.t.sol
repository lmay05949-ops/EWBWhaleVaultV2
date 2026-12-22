// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./ThreeRightEscrow.t.sol";
import "../contracts/rights/EWBDeedAaveFacility.sol";

// Unit tests use the existing disclosed collection/registry/feed fixtures only.
// They do not claim a Mainnet deed lock, lender acceptance or borrow.
contract EWBDeedAaveFacilityTest {
    RightVm constant vm = RightVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant FUNDER = address(0xBEEF);
    address constant FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address constant PARENT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    EWBDeedAaveFacility facility;
    ThreeRightEscrow deed;

    function setUp() public {
        vm.chainId(1);
        vm.warp(1797955200);
        vm.etch(FEED, address(new FixtureFeed()).code);
        vm.etch(REGISTRY, address(new FixtureRegistry()).code);
        vm.etch(PARENT, address(new FixtureCollection()).code);
        EWBFloorOracleFresh oracle = new EWBFloorOracleFresh(FEED);
        vm.prank(BALLET);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(BALLET);
        oracle.setTierFloor(1, 22 ether);
        vm.prank(BALLET);
        facility = new EWBDeedAaveFacility(FUNDER);
        deed = new ThreeRightEscrow(oracle, IFinalFacility(address(facility)), address(facility));
        vm.prank(BALLET);
        facility.bindIssuer(deed);
        FixtureCollection(PARENT).configure(address(deed));
        vm.prank(BALLET);
        deed.lockAndMint(keccak256("test deed only"));
        uint256 dueAt = deed.lockedAt() + 365 days;
        vm.prank(BALLET);
        deed.bindTerms(dueAt, [uint256(190000e6),190000e6,20000e6]);
    }

    function _expect(string memory reason) private {
        vm.expectRevert(abi.encodeWithSignature("Error(string)", reason));
    }

    function testFacilityRejectsWrongCertificateAndFabricatedRecovery() public {
        _expect("wrong certificate");
        facility.terms(address(deed), 2);
        _expect("Recovery provider not implemented");
        facility.recoveryProof(address(deed), 1, bytes32(uint256(8)));
    }

    function testFacilityDoesNotTreatDeedFaceAsBorrowApproval() public {
        require(deed.confirmed() && deed.FACE() == 652 ether);
        require(facility.liveDebt() == 0 && !facility.settlementVerified(address(deed),1));
        _expect("draw unavailable");
        vm.prank(BALLET);
        facility.draw(10_000e6);
        _expect("funder");
        vm.prank(BALLET);
        facility.acceptFunding();
        vm.prank(FUNDER);
        facility.acceptFunding();
        _expect("deed gate");
        vm.prank(BALLET);
        facility.draw(10_000e6);
        require(!facility.drawn());
    }

    function testFirstDrawMustBeTenThousandAndTermCapsNewDraws() public {
        vm.prank(FUNDER);
        facility.acceptFunding();
        require(facility.nominalHeadroom() == 400_000e6);
        _expect("first draw or amount");
        vm.prank(BALLET);
        facility.draw(400_000e6);
        vm.warp(deed.maturity());
        require(facility.nominalHeadroom() == 0);
        _expect("deed gate");
        vm.prank(BALLET);
        facility.draw(10_000e6);
    }

    function testFacilityUndrawnCancellationReturnsCertificateButDoesNotBypassTerm() public {
        vm.prank(FUNDER);
        facility.acceptFunding();
        vm.prank(BALLET);
        deed.safeTransferFrom(BALLET, address(facility),1);
        require(deed.ownerOf(1) == address(facility));
        vm.prank(BALLET);
        facility.cancelUndrawn();
        require(deed.ownerOf(1) == BALLET && facility.settlementVerified(address(deed),1));
        _expect("term or custody");
        vm.prank(BALLET);
        deed.release();
        require(deed.active());
    }
}


// Deterministic LOCAL test fixtures only. They are not Aave bytecode and do not
// establish real collateral, reserve liquidity, collection hooks or solvency.
contract LocalUSDCForRevolver {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amount) external { balanceOf[to] += amount; }
    function approve(address to, uint256 amount) external returns (bool) {
        allowance[msg.sender][to] = amount; return true;
    }
    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount; balanceOf[to] += amount; return true;
    }
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount; balanceOf[to] += amount; return true;
    }
}
contract LocalDebtForRevolver {
    mapping(address => uint256) public scaledBalanceOf;
    mapping(address => mapping(address => uint256)) public borrowAllowance;
    function balanceOf(address user) external view returns (uint256) { return scaledBalanceOf[user]; }
    function approveDelegation(address to, uint256 amount) external { borrowAllowance[msg.sender][to] = amount; }
    function borrow(address from, address caller, uint256 amount) external {
        borrowAllowance[from][caller] -= amount; scaledBalanceOf[from] += amount;
    }
    function repay(address user, uint256 amount) external { scaledBalanceOf[user] -= amount; }
}
contract LocalPoolForRevolver {
    bool public tamperDeed;
    function setTamperDeed(bool value) external { tamperDeed = value; }
    LocalUSDCForRevolver constant TOKEN = LocalUSDCForRevolver(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);
    LocalDebtForRevolver constant DEBT = LocalDebtForRevolver(0x72E95b8931767C79bA4EeE721354d6E99a61D004);
    function getUserAccountData(address user) external view returns (uint256,uint256,uint256,uint256,uint256,uint256) {
        uint256 debt = DEBT.scaledBalanceOf(user);
        return (1000000e8,debt*100,1000000e8,8400,8100,2e18);
    }
    function borrow(address asset,uint256 amount,uint256 mode,uint16,address user) external {
        require(asset == address(TOKEN) && mode == 2);
        DEBT.borrow(user,msg.sender,amount); TOKEN.mint(msg.sender, amount);
        if (tamperDeed) FixtureCollection(0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4).breakBinding(9332);
    }
    function repay(address asset,uint256 amount,uint256 mode,address user) external returns (uint256) {
        require(asset == address(TOKEN) && mode == 2);
        require(TOKEN.transferFrom(msg.sender,address(this),amount));
        DEBT.repay(user,amount); return amount;
    }
}
contract LocalRevolverAccountingTest is EWBDeedAaveFacilityTest {
    function testDrawRollsBackIfDeedBindingChangesDuringBorrow() public {
        vm.etch(facility.USDC(),address(new LocalUSDCForRevolver()).code);
        vm.etch(facility.USDC_DEBT(),address(new LocalDebtForRevolver()).code);
        vm.etch(facility.POOL(),address(new LocalPoolForRevolver()).code);
        LocalUSDCForRevolver usdc = LocalUSDCForRevolver(facility.USDC());
        LocalDebtForRevolver debt = LocalDebtForRevolver(facility.USDC_DEBT());
        vm.prank(FUNDER);
        facility.acceptFunding();
        vm.prank(BALLET);
        deed.safeTransferFrom(BALLET,address(facility),1);
        vm.prank(FUNDER);
        debt.approveDelegation(address(facility),10_000e6);
        LocalPoolForRevolver(facility.POOL()).setTamperDeed(true);
        vm.expectRevert(abi.encodeWithSignature("Error(string)","deed changed during draw"));
        vm.prank(BALLET);
        facility.draw(10_000e6);
        require(usdc.balanceOf(BALLET) == 0 && debt.balanceOf(FUNDER) == 0);
        require(!facility.drawn() && deed.rightsEnforcementVerified());
        require(debt.borrowAllowance(FUNDER,address(facility)) == 10_000e6);
    }

    function testSequentialLoanRequiresFullRepaymentAndRenewedDelegation() public {
        vm.etch(facility.USDC(),address(new LocalUSDCForRevolver()).code);
        vm.etch(facility.USDC_DEBT(),address(new LocalDebtForRevolver()).code);
        vm.etch(facility.POOL(),address(new LocalPoolForRevolver()).code);
        LocalUSDCForRevolver usdc = LocalUSDCForRevolver(facility.USDC());
        LocalDebtForRevolver debt = LocalDebtForRevolver(facility.USDC_DEBT());
        vm.prank(FUNDER);
        facility.acceptFunding();
        vm.prank(BALLET);
        deed.safeTransferFrom(BALLET,address(facility),1);
        vm.prank(FUNDER);
        debt.approveDelegation(address(facility),10_000e6);
        vm.prank(BALLET);
        facility.draw(10_000e6);
        require(facility.liveDebt() == 10_000e6 && facility.nominalHeadroom() == 0);
        require(usdc.balanceOf(BALLET) == 10_000e6 && facility.drawCount() == 1);
        require(usdc.balanceOf(address(facility)) == 0 && deed.rightsEnforcementVerified());
        vm.expectRevert(abi.encodeWithSignature("Error(string)","prior loan unsettled"));
        vm.prank(BALLET);
        facility.draw(1e6);
        vm.prank(BALLET);
        usdc.approve(address(facility),5_000e6);
        vm.prank(BALLET);
        facility.repay(5_000e6);
        require(facility.liveDebt() == 5_000e6 && facility.nominalHeadroom() == 0);
        vm.expectRevert(abi.encodeWithSignature("Error(string)","prior loan unsettled"));
        vm.prank(BALLET);
        facility.draw(5_000e6);
        vm.prank(BALLET);
        usdc.approve(address(facility),5_000e6);
        vm.prank(BALLET);
        facility.repay(5_000e6);
        require(facility.liveDebt() == 0 && facility.nominalHeadroom() == 400_000e6);
        require(!facility.closed() && deed.ownerOf(1) == address(facility) && deed.active());
        vm.expectRevert(abi.encodeWithSignature("Error(string)","credit limit"));
        vm.prank(BALLET);
        facility.draw(400_001e6);
        vm.expectRevert(abi.encodeWithSignature("Error(string)","bounded delegation required"));
        vm.prank(BALLET);
        facility.draw(5_000e6);
        vm.prank(FUNDER);
        debt.approveDelegation(address(facility),5_000e6);
        vm.prank(BALLET);
        facility.draw(5_000e6);
        require(facility.cumulativeDrawn() == 15_000e6 && facility.liveDebt() == 5_000e6);
        vm.expectRevert(abi.encodeWithSignature("Error(string)","unsettled"));
        vm.prank(BALLET);
        facility.closeFacility();
        vm.prank(BALLET);
        usdc.approve(address(facility),5_000e6);
        vm.prank(BALLET);
        facility.repay(5_000e6);
        require(facility.liveDebt() == 0 && facility.nominalHeadroom() == 400_000e6);
        require(!facility.closed() && deed.ownerOf(1) == address(facility) && deed.active());
        vm.prank(FUNDER);
        debt.approveDelegation(address(facility),1_000e6);
        vm.prank(BALLET);
        facility.draw(1_000e6);
        vm.prank(BALLET);
        usdc.approve(address(facility),1_000e6);
        vm.prank(BALLET);
        facility.repay(1_000e6);
        vm.prank(BALLET);
        facility.closeFacility();
        require(facility.closed() && facility.nominalHeadroom() == 0 && deed.ownerOf(1) == BALLET && deed.active());
        vm.expectRevert(abi.encodeWithSignature("Error(string)","draw unavailable"));
        vm.prank(BALLET);
        facility.draw(1_000e6);
    }
}
