// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "../contracts/rights/ThreeRightEscrow.sol";

interface RightVm {
    function chainId(uint256) external;
    function warp(uint256) external;
    function etch(address, bytes calldata) external;
    function prank(address) external;
    function expectRevert(bytes calldata) external;
    function envString(string calldata) external returns (string memory);
    function envUint(string calldata) external returns (uint256);
    function createSelectFork(string calldata, uint256) external returns (uint256);
}

contract FixtureCollection {
    struct Entry {
        address issuer;
        uint256 certificate;
        address ledger;
    }
    mapping(uint256 => Entry) public encumbrance;
    address public authorised;

    function configure(address v) external {
        authorised = v;
    }

    function ownerOf(uint256) external pure returns (address) {
        return 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    }

    function encumber(uint256 id, uint256 certificate, address facility) external {
        require(msg.sender == authorised && encumbrance[id].issuer == address(0), "already pledged");
        encumbrance[id] = Entry(msg.sender, certificate, facility);
    }

    function releaseRight(uint256 id, uint256 certificate) external {
        require(encumbrance[id].issuer == msg.sender && encumbrance[id].certificate == certificate);
        delete encumbrance[id];
    }

    function exercise(uint256 id) external view {
        require(encumbrance[id].issuer == address(0), "encumbered");
    }

    function breakBinding(uint256 id) external {
        delete encumbrance[id];
    }
}

contract FixtureFacility {
    bool public writeOff;
    bool public flag;
    bool public verified = true;
    uint256 public amount;
    uint256 public right;
    uint256 public prior;
    uint256 public total;
    address public destination;

    function evidence(bool d, bool w, bool paid) external {
        flag = d;
        writeOff = w;
        verified = paid;
    }

    function defaultStatus(address v, uint256) external view returns (bytes32, uint256, bool, bool) {
        return (bytes32(uint256(77)), ThreeRightEscrow(v).maturity(), flag, writeOff);
    }

    function settlementVerified(address, uint256) external view returns (bool) {
        return verified;
    }

    function recoveryProof(address, uint256, bytes32)
        external
        view
        returns (bytes32, uint256, address, uint256, uint256, uint256)
    {
        return (bytes32(uint256(77)), right, destination, amount, prior, total);
    }

    function report(uint256 token, address to, uint256 value, uint256 previously, uint256 sum, bytes32 ref) external {
        right = token;
        destination = to;
        amount = value;
        prior = previously;
        total = sum;
        ThreeRightEscrow(issuer).recordRecovery(ref);
    }

    function notify() external {
        ThreeRightEscrow(issuer).recordDefault();
    }

    address public issuer;
    bool public closed;
    uint256 public debt;
    bool public offline;

    function configure(address v) external {
        issuer = v;
    }

    function record(bool c, uint256 d, bool off) external {
        closed = c;
        debt = d;
        offline = off;
    }

    function terms(address v, uint256 id) external view returns (address, address, bool, uint256) {
        require(!offline && v == issuer && id == 1, "unavailable");
        return (address(this), 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48, closed, debt);
    }

    function giveBack(ThreeRightEscrow v) external {
        v.transferFrom(address(this), v.BALLET(), 1);
    }
}

contract FallingFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, 1000e8, block.timestamp, block.timestamp, 1);
    }
}

contract FixtureFeed {
    function decimals() external pure returns (uint8) {
        return 8;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, 2000e8, block.timestamp, block.timestamp, 1);
    }
}

contract FixtureRegistry {
    function createAccount(address impl, bytes32 salt, uint256 chain, address nft, uint256 id)
        external
        returns (address a)
    {
        bytes memory init = abi.encodePacked(
            hex"3d60ad80600a3d3981f3",
            hex"363d3d373d3d3d363d73",
            impl,
            hex"5af43d82803e903d91602b57fd5bf3",
            abi.encode(salt, chain, nft, id)
        );
        assembly { a := create(0, add(init, 32), mload(init)) }
        require(a != address(0));
    }
}

abstract contract RightSetup {
    RightVm constant vm = RightVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant ballet = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant feed = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address constant parent = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address constant registry = 0x000000006551c19487814612e58FE06813775758;
    ThreeRightEscrow vault;
    FixtureFacility ledger;
    FixtureCollection collection = FixtureCollection(parent);

    function setupVault(bool fixture) internal {
        EWBFloorOracleFresh oracle = new EWBFloorOracleFresh(feed);
        vm.prank(ballet);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(ballet);
        oracle.setTierFloor(1, 22 ether);
        ledger = new FixtureFacility();
        vault = new ThreeRightEscrow(oracle, IFinalFacility(address(ledger)), address(ledger));
        ledger.configure(address(vault));
        if (fixture) {
            vm.etch(parent, address(new FixtureCollection()).code);
            collection.configure(address(vault));
            vm.prank(ballet);
            vault.lockAndMint(keccak256("simulated three-right deed"));
            vm.prank(ballet);
            vault.bindTerms(block.timestamp + 2, [uint256(40e6), 40e6, 20e6]);
        }
    }

    function exerciseDefault() internal {
        vm.prank(ballet);
        vault.transferFrom(ballet, address(ledger), 1);
        ledger.record(false, 60e6, false);
        ledger.evidence(true, false, false);
        vm.warp(vault.maturity());
        failReason("not overdue or recorded");
        ledger.notify();
        vm.warp(block.timestamp + 1);
        failReason("facility only");
        vault.recordDefault();
        ledger.evidence(false, false, false);
        failReason("default evidence");
        ledger.notify();
        ledger.evidence(true, false, false);
        ledger.record(false, 0, false);
        failReason("default evidence");
        ledger.notify();
        ledger.record(false, 60e6, false);
        ledger.notify();
        require(!vault.confirmed() && vault.defaultClaim() == 60e6);
        failReason("not overdue or recorded");
        ledger.notify();
        uint256[3] memory list = vault.ids();
        for (uint256 i; i < 3; i++) {
            RestrictedAccount a = RestrictedAccount(payable(vault.accountOf(list[i])));
            require(a.blocked() && a.defaultReference() == vault.defaultReference());
            vm.expectRevert(abi.encodeWithSelector(RestrictedAccount.Unauthorised.selector));
            a.acknowledgeRecovery(bytes32(uint256(1)), 1);
        }
        bytes32 receipt = bytes32(uint256(5));
        ledger.record(false, 30e6, false);
        failReason("scope");
        ledger.report(4283, ballet, 30e6, 60e6, 30e6, receipt);
        failReason("scope");
        ledger.report(9332, address(44), 30e6, 60e6, 30e6, receipt);
        failReason("right limit");
        ledger.report(8949, ballet, 30e6, 60e6, 30e6, receipt);
        failReason("claim limit");
        ledger.report(9332, ballet, 30e6, 59e6, 30e6, receipt);
        ledger.report(9332, ballet, 30e6, 60e6, 30e6, receipt);
        failReason("receipt");
        ledger.report(9332, ballet, 30e6, 60e6, 30e6, receipt);
        ledger.record(true, 0, false);
        failReason("claim limit");
        ledger.report(9246, ballet, 31e6, 31e6, 61e6, bytes32(uint256(6)));
        ledger.report(9246, ballet, 30e6, 30e6, 60e6, bytes32(uint256(6)));
        require(vault.recovered() == 60e6);
        ledger.giveBack(vault);
        vm.warp(vault.expiresAt());
        ledger.evidence(true, true, true);
        failReason("not paid");
        vm.prank(ballet);
        vault.release();
        ledger.evidence(true, false, false);
        failReason("not paid");
        vm.prank(ballet);
        vault.release();
        ledger.evidence(true, false, true);
        vm.prank(ballet);
        vault.release();
        require(!vault.active());
    }

    function failReason(string memory message) internal {
        vm.expectRevert(abi.encodeWithSignature("Error(string)", message));
    }

    function checkAccounts() internal {
        require(vault.ownerOf(1) == ballet && vault.balanceOf(ballet) == 1 && vault.confirmed());
        require(vault.supportsInterface(0x80ac58cd));
        RestrictedAccount receipt = RestrictedAccount(payable(vault.certificateAccount()));
        require(receipt.owner() == ballet && receipt.blocked());
        (uint256 chain, address nft, uint256 id) = receipt.token();
        require(chain == 1 && nft == address(vault) && id == 1);
        uint256[3] memory list = vault.ids();
        for (uint256 i; i < 3; i++) {
            RestrictedAccount a = RestrictedAccount(payable(vault.accountOf(list[i])));
            require(a.blocked() && a.owner() == ballet && a.isValidSigner(ballet, "") == bytes4(0));
            require(a.isValidSignature(bytes32(0), "") == 0xffffffff);
            vm.expectRevert(abi.encodeWithSelector(RestrictedAccount.Restricted.selector));
            vm.prank(ballet);
            a.execute(address(this), 0, "", 0);
            vm.expectRevert(abi.encodeWithSignature("Error(string)", "encumbered"));
            collection.exercise(list[i]);
        }
        collection.exercise(4283);
        require(vault.accountOf(4283) == address(0));
    }
}

contract ThreeRightsLocal is RightSetup {
    function setUp() public {
        vm.chainId(1);
        vm.warp(1700000000);
        vm.etch(feed, address(new FixtureFeed()).code);
        vm.etch(registry, address(new FixtureRegistry()).code);
        setupVault(true);
    }

    function testDeedAndValueCeilings() public {
        require(vault.deedDigest() == keccak256("simulated three-right deed"));
        failReason("outside deed");
        vault.faceFor(4283);
        require(vault.faceFor(9332) + vault.faceFor(9246) + vault.faceFor(8949) == 652 ether);
    }
}

contract DeedLimitTest is RightSetup {
    function testValueCapsAndFallingPrice() public {
        vm.chainId(1);
        vm.warp(1700000000);
        vm.etch(feed, address(new FixtureFeed()).code);
        vm.etch(registry, address(new FixtureRegistry()).code);
        vm.etch(parent, address(new FixtureCollection()).code);
        setupVault(false);
        collection.configure(address(vault));
        vm.prank(ballet);
        failReason("missing deed");
        vault.lockAndMint(0);
        vm.prank(ballet);
        vault.lockAndMint(keccak256("fixture"));
        vm.prank(ballet);
        vault.bindTerms(block.timestamp + 30 days, [uint256(1000000e6), 1000000e6, 1000000e6]);
        vm.prank(ballet);
        vault.transferFrom(ballet, address(ledger), 1);
        vm.warp(vault.maturity() + 1);
        ledger.record(false, 2000000e6, false);
        ledger.evidence(true, false, false);
        ledger.notify();
        require(vault.defaultClaim() == 1304000e6);
        require(RestrictedAccount(payable(vault.accountOf(8949))).recoveryLimitUSDC() == 44000e6);
        require(RestrictedAccount(payable(vault.accountOf(9332))).recoveryLimitUSDC() == 630000e6);
        vm.etch(feed, address(new FallingFeed()).code);
        ledger.record(false, 1970000e6, false);
        failReason("deed ceiling");
        ledger.report(8949, ballet, 30000e6, 2000000e6, 30000e6, bytes32(uint256(1)));
        require(vault.recovered() == 0);
    }
}

contract ThreeRightsReleaseLocal is RightSetup {
    function setUp() public {
        vm.chainId(1);
        vm.warp(1700000000);
        vm.etch(feed, address(new FixtureFeed()).code);
        vm.etch(registry, address(new FixtureRegistry()).code);
        setupVault(true);
    }

    function testDefaultClause() public {
        exerciseDefault();
    }

    function testBalletAndAccountRestrictions() public {
        checkAccounts();
    }

    function testSingleIssueAndDestination() public {
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "owner or used"));
        vm.prank(ballet);
        vault.lockAndMint(keccak256("simulated three-right deed"));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "restricted destination"));
        vm.prank(ballet);
        vault.transferFrom(ballet, address(123), 1);
        vm.prank(ballet);
        vault.transferFrom(ballet, address(ledger), 1);
        require(vault.ownerOf(1) == address(ledger) && vault.rightsEnforcementVerified());
        ledger.giveBack(vault);
        require(vault.ownerOf(1) == ballet);
    }

    function testNoReleaseWithoutReturn() public {
        vm.prank(ballet);
        vault.transferFrom(ballet, address(ledger), 1);
        ledger.record(true, 0, false);
        vm.warp(vault.expiresAt());
        reject("term or custody");
        ledger.giveBack(vault);
        vm.prank(ballet);
        vault.release();
        require(!RestrictedAccount(payable(vault.certificateAccount())).blocked());
    }

    function testBrokenEvidenceStopsTransfer() public {
        collection.breakBinding(9246);
        require(!vault.confirmed());
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "not eligible"));
        vm.prank(ballet);
        vault.transferFrom(ballet, address(ledger), 1);
    }

    function testExpiryAndSettlement() public {
        uint256 end = vault.expiresAt();
        require(end == block.timestamp + 730 days);
        ledger.record(true, 0, false);
        vm.warp(end - 1);
        reject("term or custody");
        vm.warp(end);
        ledger.record(false, 0, false);
        reject("unsettled");
        ledger.record(true, 1, false);
        reject("unsettled");
        ledger.record(true, 0, true);
        reject("unavailable");
        require(vault.rightsEnforcementVerified() && !vault.confirmed());
        ledger.record(true, 0, false);
        vm.prank(ballet);
        vault.release();
        require(!vault.active() && !vault.confirmed() && vault.ownerOf(1) == ballet);
        uint256[3] memory list = vault.ids();
        for (uint256 i; i < 3; i++) {
            collection.exercise(list[i]);
            require(!vault.restricted(vault.accountOf(list[i])));
        }
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "not eligible"));
        vm.prank(ballet);
        vault.transferFrom(ballet, address(ledger), 1);
    }

    function reject(string memory why) internal {
        vm.expectRevert(abi.encodeWithSignature("Error(string)", why));
        vm.prank(ballet);
        vault.release();
    }
}

contract OwnerOnlyFixture {
    function ownerOf(uint256) external pure returns (address) {
        return 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    }
}

contract RightChecksLocal is RightSetup {
    function setUp() public {
        vm.chainId(1);
        vm.warp(1700000000);
        vm.etch(feed, address(new FixtureFeed()).code);
        vm.etch(registry, address(new FixtureRegistry()).code);
        setupVault(false);
    }

    function blocked(uint256 id, ThreeRightEscrow.RightCheck why) internal {
        vm.expectRevert(abi.encodeWithSelector(ThreeRightEscrow.RightBlocked.selector, id, why));
        vm.prank(ballet);
        vault.lockAndMint(keccak256("fixture"));
        require(vault.deedDigest() == 0 && vault.lockedAt() == 0 && vault.balanceOf(ballet) == 0);
    }

    function testMissingHook() public {
        vm.etch(parent, address(new OwnerOnlyFixture()).code);
        ThreeRightEscrow.RightCheck[3] memory checks = vault.checkRights();
        for (uint256 i; i < 3; i++) require(checks[i] == ThreeRightEscrow.RightCheck.RecordUnavailable);
        blocked(9332, ThreeRightEscrow.RightCheck.RecordUnavailable);
    }

    function testPartialExistingClaimOnLastRight() public {
        vm.etch(parent, address(new FixtureCollection()).code);
        collection.configure(address(this));
        collection.encumber(8949, 0, address(0));
        collection.configure(address(vault));
        blocked(8949, ThreeRightEscrow.RightCheck.AlreadyClaimed);
    }

    function testClearIsNotCertification() public {
        vm.etch(parent, address(new FixtureCollection()).code);
        ThreeRightEscrow.RightCheck[3] memory checks = vault.checkRights();
        for (uint256 i; i < 3; i++) require(checks[i] == ThreeRightEscrow.RightCheck.Clear);
        require(!vault.confirmed());
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "already pledged"));
        vm.prank(ballet);
        vault.lockAndMint(keccak256("fixture"));
        require(vault.balanceOf(ballet) == 0);
    }
}

contract ThreeRightsFork is RightSetup {
    event log_named_uint(string key, uint256 value);
    event log_bytes(bytes reason);

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_RPC_URL"), vm.envUint("FORK_BLOCK_NUMBER"));
        require(block.chainid == 1);
        emit log_named_uint("fork", block.number);
    }

    function testDefaultWithFixtureCollectionAndFacility() public {
        setupVault(true);
        exerciseDefault();
    }

    function testActualCollectionPreflight() public {
        setupVault(false);
        uint256[3] memory list = vault.ids();
        for (uint256 i; i < 3; i++) {
            require(IParentOwner(parent).ownerOf(list[i]) == ballet);
        }
        ThreeRightEscrow.RightCheck[3] memory checks = vault.checkRights();
        for (uint256 i; i < 3; i++) {
            emit log_named_uint("right ID", list[i]);
            emit log_named_uint("preflight code", uint256(checks[i]));
        }
        (bool ok, bytes memory status) = parent.staticcall(abi.encodeCall(IEnforcingCollection.encumbrance, (9332)));
        emit log_named_uint("collection exposes expected status", ok && status.length == 96 ? 1 : 0);
        vm.prank(ballet);
        (bool minted, bytes memory why) =
            address(vault).call(abi.encodeCall(vault.lockAndMint, (keccak256("simulated three-right deed"))));
        emit log_bytes(why);
        require(!minted && !vault.active() && vault.balanceOf(ballet) == 0 && !vault.confirmed(), "unexpected mint");
    }

    function testSimulatedCollectionRealRegistryAndFeed() public {
        setupVault(true);
        checkAccounts();
    }
}
