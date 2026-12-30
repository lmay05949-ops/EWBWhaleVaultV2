// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBCreditBridge.sol";
import {DeedGateMock} from "./DeedGateMock.sol";

interface VmRoundLoop {
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function expectPartialRevert(bytes4 selector) external;
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function serializeBool(string calldata objectKey, string calldata valueKey, bool value)
        external
        returns (string memory);
    function serializeString(string calldata objectKey, string calldata valueKey, string calldata value)
        external
        returns (string memory);
    function serializeUint(string calldata objectKey, string calldata valueKey, uint256 value)
        external
        returns (string memory);
    function writeJson(string calldata json, string calldata path) external;
}

contract RoundMockUsdc {
    uint8 public constant decimals = 6;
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
        if (balanceOf[msg.sender] < amount) return false;
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount) return false;
        if (balanceOf[from] < amount) return false;
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract RoundMockVault {
    struct Lock {
        uint256[] tokenIds;
        uint256 faceETH;
        uint256 faceUSD;
        uint256 lockedAt;
        uint256 expiresAt;
        bool active;
        string purpose;
    }

    mapping(uint256 => Lock) private _locks;
    address public oracle;
    address public creditBridge;

    function setOracle(address oracle_) external {
        oracle = oracle_;
    }

    function setCreditBridge(address bridge) external {
        creditBridge = bridge;
    }

    function setLock(
        uint256 lockId,
        uint256[] calldata tokenIds,
        uint256 faceETH,
        uint256 faceUSD,
        uint256 lockedAt,
        uint256 expiresAt,
        bool active,
        string calldata purpose
    ) external {
        Lock storage lock = _locks[lockId];
        lock.tokenIds = tokenIds;
        lock.faceETH = faceETH;
        lock.faceUSD = faceUSD;
        lock.lockedAt = lockedAt;
        lock.expiresAt = expiresAt;
        lock.active = active;
        lock.purpose = purpose;
    }

    function getLock(uint256 lockId)
        external
        view
        returns (
            uint256[] memory tokenIds,
            uint256 faceETH,
            uint256 faceUSD,
            uint256 lockedAt,
            uint256 expiresAt,
            bool active,
            string memory purpose
        )
    {
        Lock storage lock = _locks[lockId];
        return (
            lock.tokenIds,
            lock.faceETH,
            lock.faceUSD,
            lock.lockedAt,
            lock.expiresAt,
            lock.active,
            lock.purpose
        );
    }
}

contract RoundMockOracle {
    uint256 private _floor;
    uint256 private _ethUsd;
    bool private _manual;
    uint256 private _setAt;
    uint256 private _maxAge;

    function set(uint256 floor_, uint256 ethUsd_, bool manual_, uint256 setAt_, uint256 maxAge_)
        external
    {
        _floor = floor_;
        _ethUsd = ethUsd_;
        _manual = manual_;
        _setAt = setAt_;
        _maxAge = maxAge_;
    }

    function getFloorPriceETH() external view returns (uint256) {
        return _floor;
    }

    function getETHUSDPrice() external view returns (uint256) {
        return _ethUsd;
    }

    function useManualFloor() external view returns (bool) {
        return _manual;
    }

    function manualFloorSetAt() external view returns (uint256) {
        return _setAt;
    }

    function manualFloorMaxAge() external view returns (uint256) {
        return _maxAge;
    }
}

/// Unit tests for the eight-step round loop in EWBCreditBridge, against the same
/// mocks the bridge suite uses: a mock vault holding the lock, a mock legacy
/// oracle and a mock USDC with a funded funding address. No fork, no network.
contract EWBRoundLoopTest {
    VmRoundLoop private constant vm = VmRoundLoop(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    uint256 private constant ONE_USDC = 1e6;
    uint256 private constant FACE_ETH = 315 ether;
    uint256 private constant FACE_USD = 630_000e8;
    uint256 private constant FLOOR = 315 ether;
    uint256 private constant ETH_USD = 2_000e18;
    uint256 private constant MAX_PRINCIPAL = 189_000 * ONE_USDC;
    uint256 private constant FACILITY = 1_000_000 * ONE_USDC;

    address private constant BORROWER = address(0xB0B);
    address private constant FUNDING = address(0xF00D);
    address private constant OTHER = address(0x0BAD);

    uint256 private now;

    EWBCreditBridge private bridge;
    RoundMockUsdc private usdc;
    RoundMockVault private vault;
    RoundMockOracle private oracle;

    function setUp() public {
        now = 1_800_000_000;
        vm.warp(now);

        usdc = new RoundMockUsdc();
        vault = new RoundMockVault();
        oracle = new RoundMockOracle();
        bridge = new EWBCreditBridge();

        vault.setOracle(address(oracle));
        vault.setCreditBridge(address(bridge));
        _setLock(1, 636, FACE_ETH, FACE_USD, now - 1, now + 30 days, true);
        oracle.set(FLOOR, ETH_USD, false, 0, 0);

        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(address(usdc));
        bridge.setFundingAddress(FUNDING);
        bridge.setMaxPerLockUsdc(MAX_PRINCIPAL);

        DeedGateMock deed = new DeedGateMock();
        deed.setVault(address(vault));
        bridge.setDeedAuthority(address(deed));

        usdc.mint(FUNDING, FACILITY);
        vm.prank(FUNDING);
        usdc.approve(address(bridge), type(uint256).max);
    }

    function _setLock(
        uint256 lockId,
        uint256 tokenId,
        uint256 faceETH,
        uint256 faceUSD,
        uint256 lockedAt,
        uint256 expiresAt,
        bool active
    ) private {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        vault.setLock(lockId, ids, faceETH, faceUSD, lockedAt, expiresAt, active, "round loop");
    }

    function _fundBorrower(address who, uint256 amount) private {
        usdc.mint(who, amount);
        vm.prank(who);
        usdc.approve(address(bridge), amount);
    }

    function _roundState(uint256 roundId) private view returns (uint8) {
        return bridge.roundState(roundId);
    }

    // ── The eight steps ────────────────────────────────────────────────

    function testRoundLoopEightStepsInOrder() public {
        // Step 1, 2 and 3 as views before any round exists.
        (uint256 faceETH, uint256 faceUSD, uint256 floorETH, uint256 ethUsd, uint256 maxCredit) =
            bridge.verifyLock(1);
        require(faceETH == FACE_ETH && faceUSD == FACE_USD, "lock face");
        require(floorETH == FLOOR && ethUsd == ETH_USD, "oracle valuation");
        require(maxCredit == MAX_PRINCIPAL, "credit limit");
        require(bridge.facilityUsdc() == FACILITY, "facility usdc");
        require(bridge.nextRoundAllowed(1), "round allowed before any debt");
        require(bridge.roundCount() == 0, "no round before finance");

        // Steps 1-5 in the one finance transaction.
        uint256 loanId = bridge.finance(1, BORROWER, 100_000 * ONE_USDC);
        require(loanId == 1, "loan id");
        require(bridge.roundCount() == 1, "round count");
        require(bridge.roundsByLock(1) == 1, "rounds by lock");
        require(bridge.lastRoundByLock(1) == 1, "last round by lock");

        {
            (
                uint256 lockId,
                uint256 loanIdRead,
                address borrower,
                uint256 principal,
                uint256 openedAt,
                uint8 state
            ) = bridge.getRound(1);
            (uint256 faceRead, , uint256 floorRead, uint256 ethRead, uint256 maxCreditRead, uint256 facilityBefore) =
                bridge.getRoundValuation(1);
            require(lockId == 1 && loanIdRead == 1 && borrower == BORROWER, "round identity");
            require(principal == 100_000 * ONE_USDC, "round principal");
            require(faceRead == FACE_ETH, "round face");
            require(floorRead == FLOOR && ethRead == ETH_USD, "round valuation");
            require(maxCreditRead == MAX_PRINCIPAL, "round credit limit");
            require(facilityBefore == FACILITY, "round facility balance");
            require(openedAt == now, "round opened");
            require(state == 1, "round state open");
        }

        bool[8] memory steps = bridge.roundProgress(1);
        require(steps[0], "step 1 lock");
        require(steps[1], "step 2 oracle");
        require(steps[2], "step 3 facility");
        require(steps[3], "step 4 released");
        require(steps[4], "step 5 obligation");
        require(!steps[5], "step 6 repayment not yet");
        require(!steps[6], "step 7 reconciled not yet");
        require(!steps[7], "step 8 next round blocked by debt");

        // Step 6: part repayment does not close the round.
        _fundBorrower(BORROWER, 100_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(1, 40_000 * ONE_USDC);
        steps = bridge.roundProgress(1);
        require(steps[5], "step 6 repayment seen");
        require(bridge.outstandingByLock(1) == 60_000 * ONE_USDC, "outstanding after part");
        require(!bridge.nextRoundAllowed(1), "next round blocked by part debt");
        vm.expectPartialRevert(EWBCreditBridge.RoundNotClosed.selector);
        bridge.reconcileRound(1);

        // Step 6 completes and the loan closes.
        vm.prank(BORROWER);
        bridge.repay(1, 60_000 * ONE_USDC);
        require(bridge.outstandingByLock(1) == 0, "debt zero");
        steps = bridge.roundProgress(1);
        require(steps[5], "step 6 closed");
        require(!steps[6], "step 7 still open");

        // Step 7: reconcile USDC and outstanding debt.
        uint256 facilityBeforeReconcile = usdc.balanceOf(FUNDING);
        bridge.reconcileRound(1);
        require(_roundState(1) == 2, "round reconciled");
        steps = bridge.roundProgress(1);
        require(steps[6], "step 7 reconciled");
        require(steps[7], "step 8 next round permitted");
        {
            (uint256 lockedId, , , , uint256 openedAt, uint8 state) = bridge.getRound(1);
            (uint256 reconciledAt, uint256 facilityAtReconcile, uint256 totalOutstandingAtReconcile) =
                bridge.getRoundReconciliation(1);
            require(lockedId == 1, "round lock");
            require(openedAt == now && reconciledAt == now, "reconcile time");
            require(facilityAtReconcile == facilityBeforeReconcile, "facility at reconcile");
            require(totalOutstandingAtReconcile == 0, "total outstanding at reconcile");
            require(state == 2, "reconciled state");
        }
        require(bridge.canUnlock(1), "canUnlock after reconciled round");
        bridge.beforeUnlock(1);
        bridge.beforeWithdraw(1);
    }

    // ── Double financing refused ───────────────────────────────────────

    function testDoubleFinancingRefused() public {
        bridge.finance(1, BORROWER, 10_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.LockAlreadyFinanced.selector);
        bridge.finance(1, BORROWER, 10_000 * ONE_USDC);
        require(bridge.roundsByLock(1) == 1, "no second round while open");
        require(bridge.roundCount() == 1, "round count unchanged");
    }

    // ── Part repayment and reconciliation ───────────────────────────────

    function testPartRepaymentBlocksNextRoundUntilReconciled() public {
        bridge.finance(1, BORROWER, 50_000 * ONE_USDC);
        _fundBorrower(BORROWER, 50_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(1, 20_000 * ONE_USDC);

        require(bridge.outstandingByLock(1) == 30_000 * ONE_USDC, "part debt stands");
        require(!bridge.nextRoundAllowed(1), "next round blocked");
        vm.expectPartialRevert(EWBCreditBridge.LockAlreadyFinanced.selector);
        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.RoundNotClosed.selector);
        bridge.reconcileRound(1);
        require(_roundState(1) == 1, "round still open");
    }

    // ── Default and seizure ────────────────────────────────────────────

    function testDefaultAndSeizureWriteOffClosesTheRound() public {
        uint256 loanId = bridge.finance(1, BORROWER, 50_000 * ONE_USDC);

        vm.expectPartialRevert(EWBCreditBridge.NotDueYet.selector);
        bridge.markDefault(loanId);

        vm.warp(now + 365 days + 1);
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.markDefault(loanId);
        bridge.markDefault(loanId);
        require(!bridge.nextRoundAllowed(1), "defaulted debt blocks next round");

        // The seizure record: the owner writes the collateral off under the
        // separate agreement, which closes the loan and the obligation.
        bridge.writeOff(loanId);
        require(bridge.outstandingByLock(1) == 0, "write-off clears debt");
        require(bridge.totalWrittenOffUsdc() == 50_000 * ONE_USDC, "write-off recorded");
        require(bridge.canUnlock(1), "unlock after seizure record");
        bridge.beforeUnlock(1);
        bridge.beforeWithdraw(1);

        // Step 7 and 8: the written-off round reconciles and the lock can run
        // another round when the collateral and debt checks pass.
        uint256 facilityBefore = usdc.balanceOf(FUNDING);
        bridge.reconcileRound(1);
        require(_roundState(1) == 2, "written-off round reconciled");
        {
            (uint256 reconciledAt, uint256 facilityAtReconcile, uint256 totalOutstandingAtReconcile) =
                bridge.getRoundReconciliation(1);
            require(reconciledAt == block.timestamp, "reconcile timestamp");
            require(facilityAtReconcile == facilityBefore, "facility unchanged by write-off");
            require(totalOutstandingAtReconcile == 0, "total outstanding zero");
            require(_roundState(1) == 2, "reconciled");
        }
        // The lock itself must still be live: the warp past the loan's due date
        // also passed the 30-day lock expiry, so re-set a live expiry before the
        // next round is offered.
        _setLock(1, 636, FACE_ETH, FACE_USD, block.timestamp - 1, block.timestamp + 30 days, true);
        require(bridge.nextRoundAllowed(1), "next round after write-off and live lock");
        uint256 nextLoan = bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
        require(nextLoan == 2, "second round loan");
        require(bridge.roundsByLock(1) == 2, "second round recorded");
    }

    // ── Unlock and withdraw restricted while debt stands ───────────────

    function testUnlockAndWithdrawRestrictedWhileDebtStands() public {
        bridge.finance(1, BORROWER, 10_000 * ONE_USDC);
        require(!bridge.canUnlock(1), "canUnlock false with debt");
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeUnlock(1);
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeWithdraw(1);

        _fundBorrower(BORROWER, 10_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(1, 10_000 * ONE_USDC);
        require(bridge.canUnlock(1), "canUnlock after full repayment");
        bridge.beforeUnlock(1);
        bridge.beforeWithdraw(1);
    }

    // ── Next round permitted only when checks pass ─────────────────────

    function testNextRoundOnlyWhenCollateralAndDebtChecksPass() public {
        bridge.finance(1, BORROWER, 10_000 * ONE_USDC);
        _fundBorrower(BORROWER, 10_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(1, 10_000 * ONE_USDC);
        require(bridge.nextRoundAllowed(1), "allowed after full repay");

        // Oracle floor stale for the legacy manual path blocks the next round.
        oracle.set(FLOOR, ETH_USD, true, now - 8 days, 7 days);
        require(!bridge.nextRoundAllowed(1), "stale oracle blocks next round");
        vm.expectPartialRevert(EWBCreditBridge.OracleFloorStale.selector);
        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);

        // A dead lock blocks the next round.
        oracle.set(FLOOR, ETH_USD, false, 0, 0);
        _setLock(1, 636, FACE_ETH, FACE_USD, now - 1, now + 30 days, false);
        require(!bridge.nextRoundAllowed(1), "inactive lock blocks next round");
        vm.expectPartialRevert(EWBCreditBridge.LockNotActive.selector);
        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);

        // Restore the lock and valuation: the previous round reconciles and the
        // next round opens.
        _setLock(1, 636, FACE_ETH, FACE_USD, now - 1, now + 30 days, true);
        require(bridge.nextRoundAllowed(1), "allowed once checks pass");
        uint256 loanId = bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
        require(loanId == 2, "second round loan id");
        require(bridge.roundsByLock(1) == 2, "two rounds recorded");
        require(_roundState(1) == 2, "previous round reconciled on new finance");
        require(_roundState(2) == 1, "new round open");
    }

    // ── Reconcile guards ───────────────────────────────────────────────

    function testReconcileRoundIsOwnerOnlyAndOnce() public {
        vm.expectPartialRevert(EWBCreditBridge.RoundNotFound.selector);
        bridge.reconcileRound(9);

        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
        _fundBorrower(BORROWER, 1_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(1, 1_000 * ONE_USDC);

        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.reconcileRound(1);

        bridge.reconcileRound(1);
        vm.expectPartialRevert(EWBCreditBridge.RoundAlreadyReconciled.selector);
        bridge.reconcileRound(1);

        vm.expectPartialRevert(EWBCreditBridge.RoundNotFound.selector);
        bridge.roundProgress(9);
        vm.expectPartialRevert(EWBCreditBridge.RoundNotFound.selector);
        bridge.getRound(9);
    }
}

/// Mainnet-fork run of the same round loop. The fork is only used to read the
/// real deployed oracle (EWBGorillaOracle 0x5a82…) and to prove the loop runs
/// with a live valuation on chain ID 1; the bridge, vault and USDC mocks are
/// deployed on the fork only, so no live USDC and no live lock is touched.
/// Runs when FORK_RPC_URL (or MAINNET_RPC_URL) is set; otherwise it returns.
contract EWBRoundLoopForkTest {
    VmRoundLoop private constant vm = VmRoundLoop(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant EWB_ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    address private constant EWB_NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant USDC_MAINNET = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant BORROWER = address(0xB0B);
    address private constant FUNDING = address(0xF00D);
    uint256 private constant ONE_USDC = 1e6;

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function testForkRoundLoopAgainstLiveOracle() public {
        if (!_fork()) return;
        require(block.chainid == 1, "fork is not Ethereum Mainnet");
        require(EWB_ORACLE.code.length > 0, "live oracle has no code");
        require(EWB_NFT.code.length > 0, "live collection has no code");
        require(USDC_MAINNET.code.length > 0, "live usdc has no code");

        uint256 floor = IEWBGorillaOracleBridgeView(EWB_ORACLE).getFloorPriceETH();
        uint256 ethUsd = IEWBGorillaOracleBridgeView(EWB_ORACLE).getETHUSDPrice();
        require(floor != 0 && ethUsd != 0, "live oracle unreadable");

        // The live oracle's manual floor ages out in 7 days. Move the fork
        // clock only forward, and only to the floor's window start, so the
        // fork timestamp is never moved backwards past the live Chainlink
        // feed update (the oracle subtracts updatedAt from block.timestamp).
        if (IEWBGorillaOracleBridgeView(EWB_ORACLE).useManualFloor()) {
            uint256 setAt = IEWBGorillaOracleBridgeView(EWB_ORACLE).manualFloorSetAt();
            uint256 maxAge = IEWBGorillaOracleBridgeView(EWB_ORACLE).manualFloorMaxAge();
            require(setAt != 0 && maxAge > 2 hours, "live manual floor has no window");
            uint256 target = setAt + 1 hours;
            if (target > block.timestamp) {
                vm.warp(target);
            }
        }

        RoundMockUsdc usdc = new RoundMockUsdc();
        RoundMockVault vault = new RoundMockVault();
        EWBCreditBridge bridge = new EWBCreditBridge();

        vault.setOracle(EWB_ORACLE);
        vault.setCreditBridge(address(bridge));
        uint256[] memory ids = new uint256[](1);
        ids[0] = 636;
        vault.setLock(
            1,
            ids,
            floor,
            (floor * ethUsd) / 1e18,
            block.timestamp - 1,
            block.timestamp + 30 days,
            true,
            "fork round loop"
        );

        bridge.setVault(address(vault));
        bridge.setOracle(EWB_ORACLE);
        bridge.setUsdc(address(usdc));
        bridge.setFundingAddress(FUNDING);
        bridge.setMaxPerLockUsdc(1_000_000_000 * ONE_USDC);
        DeedGateMock deed = new DeedGateMock();
        deed.setVault(address(vault));
        bridge.setDeedAuthority(address(deed));

        uint256 principal;
        {
            (uint256 faceETH, uint256 faceUSD, uint256 floorRead, uint256 ethUsdRead, uint256 maxCredit) =
                bridge.verifyLock(1);
            require(faceETH == floor, "face");
            require(faceUSD != 0, "face usd");
            require(floorRead == floor && ethUsdRead == ethUsd, "live valuation");
            require(maxCredit != 0, "zero credit at live floor");
            principal = maxCredit;
        }
        usdc.mint(FUNDING, principal);
        vm.prank(FUNDING);
        usdc.approve(address(bridge), type(uint256).max);
        require(bridge.facilityUsdc() == principal, "facility balance");
        require(bridge.nextRoundAllowed(1), "round allowed before finance");

        // Round 1: steps 1-5.
        require(bridge.finance(1, BORROWER, principal) == 1, "fork loan id");
        require(usdc.balanceOf(BORROWER) == principal, "usdc delivered");
        {
            bool[8] memory steps = bridge.roundProgress(1);
            require(steps[0] && steps[1] && steps[2] && steps[3] && steps[4], "steps 1-5");
            require(!steps[5] && !steps[6] && !steps[7], "steps 6-8 before repayment");
        }

        // Round 1: step 6 repayment, step 7 reconcile, step 8 next round.
        usdc.mint(BORROWER, principal);
        vm.prank(BORROWER);
        usdc.approve(address(bridge), principal);
        vm.prank(BORROWER);
        bridge.repay(1, principal);
        bridge.reconcileRound(1);
        {
            bool[8] memory steps = bridge.roundProgress(1);
            require(steps[5] && steps[6] && steps[7], "steps 6-8 complete");
        }

        // Round 2 opens after the first is reconciled.
        usdc.mint(FUNDING, principal);
        require(bridge.finance(1, BORROWER, principal / 2) == 2, "fork second loan");
        require(bridge.roundsByLock(1) == 2, "two rounds run");

        _writeResult(floor, ethUsd, principal);
    }

    /// @dev Record the run: block, values, test name and what is not covered.
    function _writeResult(uint256 floor, uint256 ethUsd, uint256 principal) private {
        string memory key = "roundLoopFork";
        key = vm.serializeBool(key, "simulationOnly", true);
        key = vm.serializeBool(key, "nothingSignedOrSent", true);
        key = vm.serializeBool(key, "financialHold", true);
        key = vm.serializeString(key, "testStatus", "PASS");
        key = vm.serializeString(key, "gitCommit", vm.envOr("GITHUB_SHA", string("local")));
        key = vm.serializeString(key, "githubActionsRunId", vm.envOr("GITHUB_RUN_ID", string("local")));
        key = vm.serializeUint(key, "forkBlockNumber", block.number);
        key = vm.serializeUint(key, "chainId", block.chainid);
        key = vm.serializeString(key, "tests", "testForkRoundLoopAgainstLiveOracle");
        key = vm.serializeString(key, "oracle", "EWBGorillaOracle 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe");
        key = vm.serializeString(key, "collection", "EWB NFT 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4");
        key = vm.serializeUint(key, "liveFloorETH", floor);
        key = vm.serializeUint(key, "liveEthUsd", ethUsd);
        key = vm.serializeUint(key, "creditedUsdc", principal);
        key = vm.serializeString(
            key,
            "notCovered",
            "No live vault lock is read: the verified vault has lockCount 0 and the clone lock 2 is not wired to this bridge, so the mock vault is used on the fork. USDC is a mock on the fork (real USDC is only checked for code). The live oracle's manual floor was warped into its freshness window on the fork. Aave is not read by this loop."
        );
        vm.writeJson("roundLoopFork", "./round-loop-fork-result.json");
    }
}
