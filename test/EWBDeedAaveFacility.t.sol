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
        vm.prank(BALLET);
        deed.bindTerms(deed.lockedAt() + 365 days, [uint256(190000e6),190000e6,20000e6]);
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
