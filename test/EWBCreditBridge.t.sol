// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBCreditBridge.sol";
import {DeedGateMock} from "./DeedGateMock.sol";

interface VmBridge {
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function expectRevert(bytes4 selector) external;
    function expectRevert(bytes calldata data) external;
    function expectPartialRevert(bytes4 selector) external;
}

contract MockUSDCBridge {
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

contract MockVaultBridge {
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
        return (lock.tokenIds, lock.faceETH, lock.faceUSD, lock.lockedAt, lock.expiresAt, lock.active, lock.purpose);
    }
}

contract MockOracleBridge {
    uint256 private _floor;
    uint256 private _ethUsd;
    bool private _manual;
    uint256 private _setAt;
    uint256 private _maxAge;

    function set(uint256 floor_, uint256 ethUsd_, bool manual_, uint256 setAt_, uint256 maxAge_) external {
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

contract EWBCreditBridgeTest {
    VmBridge private constant vm = VmBridge(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    uint256 private constant ONE_USDC = 1e6;
    uint256 private constant FACE_ETH = 315 ether;
    uint256 private constant FACE_USD = 630_000e8;
    uint256 private constant FLOOR = 315 ether;
    uint256 private constant ETH_USD = 2_000e18;
    uint256 private constant MAX_PRINCIPAL = 189_000 * ONE_USDC;
    uint256 private constant FACILITY = 1_000_000 * ONE_USDC;

    address private constant BORROWER = address(0xB0B);
    address private constant PAYER = address(0xCAFE);
    address private constant OTHER = address(0x0BAD);
    address private constant FUNDING = address(0xF00D);
    uint256 private constant TOKEN_ID = 636;

    uint256 private now;

    EWBCreditBridge private bridge;
    MockUSDCBridge private usdc;
    MockVaultBridge private vault;
    MockOracleBridge private oracle;
    DeedGateMock private deed;

    function setUp() public {
        now = 1_800_000_000;
        vm.warp(now);

        usdc = new MockUSDCBridge();
        vault = new MockVaultBridge();
        oracle = new MockOracleBridge();
        bridge = new EWBCreditBridge();

        vault.setOracle(address(oracle));
        vault.setCreditBridge(address(bridge));
        _setLock(1, TOKEN_ID, FACE_ETH, FACE_USD, now - 1, now + 30 days, true);
        oracle.set(FLOOR, ETH_USD, false, 0, 0);

        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(address(usdc));
        bridge.setFundingAddress(FUNDING);
        bridge.setMaxPerLockUsdc(MAX_PRINCIPAL);

        deed = new DeedGateMock();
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
        vault.setLock(lockId, ids, faceETH, faceUSD, lockedAt, expiresAt, active, "test");
    }

    function _fundBorrower(address who, uint256 amount) private {
        usdc.mint(who, amount);
        vm.prank(who);
        usdc.approve(address(bridge), amount);
    }

    function _financeDefault() private returns (uint256) {
        return bridge.finance(1, BORROWER, MAX_PRINCIPAL);
    }

    function testFinanceRevertsWithoutDeedAuthority() public {
        EWBCreditBridge bare = new EWBCreditBridge();
        bare.setVault(address(vault));
        bare.setOracle(address(oracle));
        bare.setUsdc(address(usdc));
        bare.setFundingAddress(FUNDING);
        bare.setMaxPerLockUsdc(MAX_PRINCIPAL);
        vm.expectRevert(EWBCreditBridge.DeedAuthorityNotSet.selector);
        bare.finance(1, BORROWER, MAX_PRINCIPAL);
    }

    function testFinanceRevertsWhenDeedNotEnforced() public {
        deed.setEnforced(false);
        vm.expectRevert(EWBCreditBridge.DeedNotEnforced.selector);
        bridge.finance(1, BORROWER, MAX_PRINCIPAL);
    }

    function testFinanceRevertsWhenDeedHashEmpty() public {
        deed.setDeedHash(bytes32(0));
        vm.expectRevert(EWBCreditBridge.DeedNotEnforced.selector);
        bridge.finance(1, BORROWER, MAX_PRINCIPAL);
    }

    function testFinanceRevertsWhenDeedLockDiffers() public {
        deed.setWhaleLockId(2);
        vm.expectRevert(abi.encodeWithSelector(EWBCreditBridge.DeedLockMismatch.selector, 1));
        bridge.finance(1, BORROWER, MAX_PRINCIPAL);
    }

    function testSetDeedAuthorityRefusesAnotherVault() public {
        DeedGateMock wrong = new DeedGateMock();
        wrong.setVault(address(0xDEAD));
        EWBCreditBridge fresh = new EWBCreditBridge();
        fresh.setVault(address(vault));
        vm.expectRevert(abi.encodeWithSelector(EWBCreditBridge.DeedVaultMismatch.selector, address(0xDEAD)));
        fresh.setDeedAuthority(address(wrong));
    }

    function testSetDeedAuthorityIsOneTime() public {
        vm.expectRevert(EWBCreditBridge.ZeroAddress.selector);
        bridge.setDeedAuthority(address(deed));
    }

    function _loanSummary(uint256 loanId)
        private
        view
        returns (uint256, address, uint256, uint256, uint256, uint256, uint256)
    {
        return bridge.loanSummary(loanId);
    }

    function _loanTerms(uint256 loanId) private view returns (uint256, uint256, uint256, uint256, bool, bool) {
        return bridge.loanTerms(loanId);
    }

    // ── Configuration ────────────────────────────────────────────────────

    function testUsdcDecimalsReadIsSix() public {
        require(bridge.usdcDecimals() == 6, "usdc decimals is not 6");
    }

    function testConfigIsOwnerOnly() public {
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.setLtvBps(1000);

        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.setMaxPerLockUsdc(1);

        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.setUsdc(address(usdc));
    }

    function testSetUsdcRejectsNonContract() public {
        vm.expectPartialRevert(EWBCreditBridge.UsdcDecimalsUnavailable.selector);
        bridge.setUsdc(OTHER);
    }

    function testSetLtvRejectsZeroAndAboveOneHundred() public {
        vm.expectPartialRevert(EWBCreditBridge.InvalidBps.selector);
        bridge.setLtvBps(0);
        vm.expectPartialRevert(EWBCreditBridge.InvalidBps.selector);
        bridge.setLtvBps(10001);
    }

    function testConfigIsLockedWhileDebtIsOutstanding() public {
        _financeDefault();
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.setLtvBps(2000);
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.setFundingAddress(OTHER);
    }

    // ── Finance gates ───────────────────────────────────────────────────

    function testFinanceIsOwnerOnly() public {
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.finance(1, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsZeroBorrower() public {
        vm.expectPartialRevert(EWBCreditBridge.ZeroAddress.selector);
        bridge.finance(1, address(0), 1000 * ONE_USDC);
    }

    function testFinanceRejectsZeroPrincipal() public {
        vm.expectPartialRevert(EWBCreditBridge.ZeroValue.selector);
        bridge.finance(1, BORROWER, 0);
    }

    function testFinanceRejectsUnknownLock() public {
        vm.expectPartialRevert(EWBCreditBridge.LockNotFound.selector);
        bridge.finance(99, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsInactiveLock() public {
        _setLock(2, 640, FACE_ETH, FACE_USD, now - 1, now + 30 days, false);
        vm.expectPartialRevert(EWBCreditBridge.LockNotActive.selector);
        bridge.finance(2, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsExpiredLock() public {
        _setLock(3, 640, FACE_ETH, FACE_USD, now - 10, now - 1, true);
        vm.expectPartialRevert(EWBCreditBridge.LockExpired.selector);
        bridge.finance(3, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsEmptyTokenList() public {
        uint256[] memory none = new uint256[](0);
        vault.setLock(4, none, FACE_ETH, FACE_USD, now - 1, now + 30 days, true, "empty");
        vm.expectPartialRevert(EWBCreditBridge.NoTokens.selector);
        bridge.finance(4, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsZeroFace() public {
        _setLock(5, 641, 0, FACE_USD, now - 1, now + 30 days, true);
        vm.expectPartialRevert(EWBCreditBridge.ZeroFace.selector);
        bridge.finance(5, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsVaultOracleMismatch() public {
        vault.setOracle(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.VaultOracleMismatch.selector);
        bridge.finance(1, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsZeroFloor() public {
        oracle.set(0, ETH_USD, false, 0, 0);
        vm.expectPartialRevert(EWBCreditBridge.OracleFloorZero.selector);
        bridge.finance(1, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsZeroEthUsd() public {
        oracle.set(FLOOR, 0, false, 0, 0);
        vm.expectPartialRevert(EWBCreditBridge.OraclePriceZero.selector);
        bridge.finance(1, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsStaleManualFloor() public {
        oracle.set(FLOOR, ETH_USD, true, now - 8 days, 7 days);
        vm.expectPartialRevert(EWBCreditBridge.OracleFloorStale.selector);
        bridge.finance(1, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceAcceptsFreshManualFloor() public {
        oracle.set(FLOOR, ETH_USD, true, now - 1 days, 7 days);
        uint256 loanId = bridge.finance(1, BORROWER, 1000 * ONE_USDC);
        require(loanId == 1, "fresh floor did not finance");
    }

    function testFinanceRejectsPriceDeviation() public {
        // 4.29 ETH floor against a 315 ETH per-token face: far outside 5%.
        oracle.set(4.29 ether, ETH_USD, false, 0, 0);
        vm.expectPartialRevert(EWBCreditBridge.PriceDeviation.selector);
        bridge.finance(1, BORROWER, 1000 * ONE_USDC);
    }

    function testFinanceRejectsAboveLtv() public {
        vm.expectPartialRevert(EWBCreditBridge.AboveLtv.selector);
        bridge.finance(1, BORROWER, MAX_PRINCIPAL + 1);
    }

    function testFinanceRejectsAbovePerLockCap() public {
        bridge.setMaxPerLockUsdc(1_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.AbovePerLockCap.selector);
        bridge.finance(1, BORROWER, 1_001 * ONE_USDC);
    }

    function testFinanceRejectsInsufficientFacilityUsdc() public {
        uint256 balance = usdc.balanceOf(FUNDING);
        vm.prank(FUNDING);
        usdc.transfer(OTHER, balance - 1_000 * ONE_USDC);
        vm.expectPartialRevert(EWBCreditBridge.InsufficientFacilityUsdc.selector);
        bridge.finance(1, BORROWER, 2_000 * ONE_USDC);
    }

    function testFinanceRejectsMissingAllowance() public {
        vm.prank(FUNDING);
        usdc.approve(address(bridge), 0);
        vm.expectPartialRevert(EWBCreditBridge.UsdcTransferFailed.selector);
        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
    }

    // ── Finance and the loan record ──────────────────────────────────────

    function testFinanceTransfersUsdcAndRecordsLoan() public {
        {
            uint256 beforeFunding = usdc.balanceOf(FUNDING);
            uint256 beforeBorrower = usdc.balanceOf(BORROWER);
            uint256 loanId = bridge.finance(1, BORROWER, 100_000 * ONE_USDC);
            require(loanId == 1, "loan id");
            require(usdc.balanceOf(BORROWER) == beforeBorrower + 100_000 * ONE_USDC, "borrower usdc");
            require(usdc.balanceOf(FUNDING) == beforeFunding - 100_000 * ONE_USDC, "funding usdc");
            require(usdc.balanceOf(address(bridge)) == 0, "bridge must hold no usdc");
        }
        require(bridge.maxCreditForLock(1) == MAX_PRINCIPAL, "max credit wrong");

        {
            (
                uint256 lockId,
                address borrower,
                uint256 principal,
                uint256 outstanding,
                uint256 repaid,
                uint256 recovered,
                uint256 writtenOff
            ) = _loanSummary(1);
            require(lockId == 1, "lock id in loan");
            require(borrower == BORROWER, "borrower in loan");
            require(principal == 100_000 * ONE_USDC, "principal");
            require(outstanding == 100_000 * ONE_USDC, "outstanding");
            require(repaid == 0 && recovered == 0 && writtenOff == 0, "zero payment fields");
        }
        {
            (uint256 faceETH, uint256 faceUSD,,,,) = _loanTerms(1);
            require(faceETH == FACE_ETH && faceUSD == FACE_USD, "face snapshot");
        }
        {
            (,, uint256 fundedAt, uint256 dueAt,,) = _loanTerms(1);
            require(fundedAt == now, "funded at");
            require(dueAt == now + 365 days, "due at");
        }
        {
            (,,,, bool closed, bool defaulted) = _loanTerms(1);
            require(!closed && !defaulted, "loan open");
        }

        require(bridge.totalPrincipalUsdc() == 100_000 * ONE_USDC, "total principal");
        require(bridge.totalOutstandingUsdc() == 100_000 * ONE_USDC, "total outstanding");
        require(bridge.outstandingByLock(1) == 100_000 * ONE_USDC, "lock outstanding");
        require(!bridge.canUnlock(1), "canUnlock must be false");

        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeUnlock(1);
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeWithdraw(1);
    }

    function testDoubleFinancingRefused() public {
        _financeDefault();
        vm.expectPartialRevert(EWBCreditBridge.LockAlreadyFinanced.selector);
        bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
    }

    // ── Repayment ───────────────────────────────────────────────────────

    function testRepayPartialThenFull() public {
        _financeDefault();
        _fundBorrower(BORROWER, MAX_PRINCIPAL);

        vm.prank(BORROWER);
        bridge.repay(1, 100_000 * ONE_USDC);
        require(bridge.outstandingByLock(1) == 89_000 * ONE_USDC, "partial outstanding");
        require(!bridge.canUnlock(1), "still locked while debt stands");

        vm.expectPartialRevert(EWBCreditBridge.AboveOutstanding.selector);
        vm.prank(BORROWER);
        bridge.repay(1, 90_000 * ONE_USDC);

        uint256 fundingBefore = usdc.balanceOf(FUNDING);
        vm.prank(BORROWER);
        bridge.repay(1, 89_000 * ONE_USDC);
        require(usdc.balanceOf(FUNDING) == fundingBefore + 89_000 * ONE_USDC, "repay to funding");
        require(bridge.totalOutstandingUsdc() == 0, "total outstanding zero");
        require(bridge.totalRepaidUsdc() == MAX_PRINCIPAL, "total repaid");
        require(bridge.canUnlock(1), "canUnlock after full repay");
        bridge.beforeUnlock(1);
        bridge.beforeWithdraw(1);

        (,,,, uint256 repaid,,) = _loanSummary(1);
        (,,,, bool closed,) = _loanTerms(1);
        require(repaid == MAX_PRINCIPAL && closed, "loan not closed");
    }

    function testRepayZeroAndUnknownLoan() public {
        vm.expectPartialRevert(EWBCreditBridge.LoanNotFound.selector);
        bridge.repay(7, 1);
        _financeDefault();
        _fundBorrower(BORROWER, MAX_PRINCIPAL);
        vm.expectPartialRevert(EWBCreditBridge.ZeroRepay.selector);
        vm.prank(BORROWER);
        bridge.repay(1, 0);
    }

    function testRepayBySomeoneOtherThanBorrower() public {
        _financeDefault();
        _fundBorrower(OTHER, 1_000 * ONE_USDC);
        vm.prank(OTHER);
        bridge.repay(1, 1_000 * ONE_USDC);
        require(bridge.outstandingByLock(1) == MAX_PRINCIPAL - 1_000 * ONE_USDC, "third-party repay");
    }

    function testRepayForIsOwnerOnlyAndPullsFromPayer() public {
        _financeDefault();
        _fundBorrower(PAYER, 1_000 * ONE_USDC);
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.repayFor(1, PAYER, 1_000 * ONE_USDC);

        uint256 payerBefore = usdc.balanceOf(PAYER);
        bridge.repayFor(1, PAYER, 1_000 * ONE_USDC);
        require(usdc.balanceOf(PAYER) == payerBefore - 1_000 * ONE_USDC, "payer pulled");
        require(bridge.outstandingByLock(1) == MAX_PRINCIPAL - 1_000 * ONE_USDC, "repayFor outstanding");
    }

    function testRefinanceAfterFullRepayCreatesNewRound() public {
        _financeDefault();
        _fundBorrower(BORROWER, MAX_PRINCIPAL);
        vm.prank(BORROWER);
        bridge.repay(1, MAX_PRINCIPAL);

        uint256 loanId = bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
        require(loanId == 2, "second round loan id");
        require(bridge.lastLoanByLock(1) == 2, "last loan updated");
        require(bridge.outstandingByLock(1) == 1_000 * ONE_USDC, "new round outstanding");
    }

    // ── Default handling ────────────────────────────────────────────────

    function testMarkDefaultOnlyAfterDueAndOwnerOnly() public {
        uint256 loanId = _financeDefault();
        vm.expectPartialRevert(EWBCreditBridge.NotDueYet.selector);
        bridge.markDefault(loanId);

        vm.warp(now + 365 days + 1);
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.markDefault(loanId);

        bridge.markDefault(loanId);
        (,,,,, bool defaulted) = _loanTerms(loanId);
        require(defaulted, "not defaulted");

        vm.expectPartialRevert(EWBCreditBridge.AlreadyDefaulted.selector);
        bridge.markDefault(loanId);
    }

    function testRepayAfterDefaultIsRecordedAsRecovered() public {
        uint256 loanId = _financeDefault();
        vm.warp(now + 365 days + 1);
        bridge.markDefault(loanId);
        _fundBorrower(BORROWER, MAX_PRINCIPAL);

        vm.prank(BORROWER);
        bridge.repay(loanId, MAX_PRINCIPAL);
        require(bridge.totalRecoveredUsdc() == MAX_PRINCIPAL, "total recovered");
        require(bridge.totalRepaidUsdc() == 0, "repaid should stay zero");
        require(bridge.totalOutstandingUsdc() == 0, "outstanding zero");
        require(bridge.canUnlock(1), "unlock after recovery");

        (,,,, uint256 repaid, uint256 recovered,) = _loanSummary(loanId);
        (,,,, bool closed,) = _loanTerms(loanId);
        require(repaid == 0 && recovered == MAX_PRINCIPAL && closed, "recovered record");
    }

    function testWriteOffClosesDefaultedLoanAndRequiresDefault() public {
        uint256 loanId = _financeDefault();

        vm.expectPartialRevert(EWBCreditBridge.NotDefaulted.selector);
        bridge.writeOff(loanId);

        vm.warp(now + 365 days + 1);
        bridge.markDefault(loanId);
        bridge.writeOff(loanId);
        require(bridge.totalWrittenOffUsdc() == MAX_PRINCIPAL, "total written off");
        require(bridge.totalOutstandingUsdc() == 0, "outstanding zero after write-off");
        require(bridge.canUnlock(1), "unlock after write-off");
        (,,, uint256 outstanding,,, uint256 writtenOff) = _loanSummary(loanId);
        (,,,, bool closed, bool defaulted) = _loanTerms(loanId);
        require(outstanding == 0 && writtenOff == MAX_PRINCIPAL, "write-off record");
        require(closed && defaulted, "write-off flags");

        vm.expectPartialRevert(EWBCreditBridge.LoanClosed.selector);
        bridge.writeOff(loanId);
    }

    function testMarkDefaultRejectsUnknownAndClosedLoans() public {
        vm.expectPartialRevert(EWBCreditBridge.LoanNotFound.selector);
        bridge.markDefault(9);

        uint256 loanId = _financeDefault();
        _fundBorrower(BORROWER, MAX_PRINCIPAL);
        vm.prank(BORROWER);
        bridge.repay(loanId, MAX_PRINCIPAL);
        vm.warp(now + 366 days);
        vm.expectPartialRevert(EWBCreditBridge.LoanClosed.selector);
        bridge.markDefault(loanId);
    }

    // ── Pause ──────────────────────────────────────────────────────────

    function testPauseBlocksFinanceButNotRepay() public {
        _financeDefault();
        _fundBorrower(BORROWER, MAX_PRINCIPAL);
        bridge.pause();

        _setLock(2, 640, FACE_ETH, FACE_USD, now, now + 30 days, true);
        vm.expectPartialRevert(EWBCreditBridge.ContractPaused.selector);
        bridge.finance(2, BORROWER, 1_000 * ONE_USDC);

        vm.prank(BORROWER);
        bridge.repay(1, 1_000 * ONE_USDC);
        require(bridge.outstandingByLock(1) == MAX_PRINCIPAL - 1_000 * ONE_USDC, "repay paused");

        bridge.unpause();
        uint256 loanId = bridge.finance(2, BORROWER, 1_000 * ONE_USDC);
        require(loanId == 2, "finance after unpause");
    }

    // ── The 315 ETH deviation boundary ──────────────────────────────────

    function testDeviationBoundaryAtFivePercent() public {
        // 315 ETH per token within 5% of the floor passes at the edge.
        oracle.set(300 ether, ETH_USD, false, 0, 0); // 5.0% below 315
        uint256 loanId = bridge.finance(1, BORROWER, 1_000 * ONE_USDC);
        require(loanId == 1, "edge floor did not finance");
    }

    function testOneEthFaceAtFourPointTwentyNineFloorReverts() public {
        _setLock(6, 1, 1 ether, 1_000e8, now - 1, now + 30 days, true);
        oracle.set(4.29 ether, ETH_USD, false, 0, 0);
        vm.expectPartialRevert(EWBCreditBridge.PriceDeviation.selector);
        bridge.finance(6, BORROWER, 100 * ONE_USDC);
    }

    // ── Fresh vault guard views ──────────────────────────────────────────

    function testWhaleVaultOutstandingDebtAndRequiredFaceViews() public {
        require(bridge.whaleVault() == address(vault), "whaleVault is not the vault");
        require(bridge.outstandingDebt(1) == 0, "debt before finance");
        require(bridge.deployedForLock(1) == 0, "deployed before finance");
        require(bridge.requiredFaceETH(1) == 0, "required face before finance");

        uint256 loanId = bridge.finance(1, BORROWER, 100_000 * ONE_USDC);
        require(bridge.outstandingDebt(1) == 100_000 * ONE_USDC, "outstanding debt");
        require(bridge.deployedForLock(1) == 50 ether, "deployed ETH");

        // 100,000 USDC at 3,000 bps LTV and 2,000 USD/ETH needs
        // ceil(100000e6 * 1e4 * 1e36 / (2000e18 * 3000 * 1e6)) = 166.666…7 ETH.
        require(bridge.requiredFaceETH(1) == 166_666_666_666_666_666_667, "required face");

        _fundBorrower(BORROWER, 100_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(loanId, 100_000 * ONE_USDC);
        require(bridge.outstandingDebt(1) == 0, "debt after repay");
        require(bridge.deployedForLock(1) == 0, "deployed after repay");
        require(bridge.requiredFaceETH(1) == 0, "required face after repay");
    }

    /// The callbacks are meaningful: only the wired vault may call them, the
    /// lock's face is read back from the vault, the notified face is recorded,
    /// and an unlock notification is refused while USDC is outstanding.
    function testVaultCallbacksAreMeaningful() public {
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotVault.selector);
        bridge.onLock(1, FACE_ETH);

        vm.prank(address(vault));
        vm.expectPartialRevert(EWBCreditBridge.CallbackFaceMismatch.selector);
        bridge.onLock(1, FACE_ETH - 1 ether);

        vm.prank(address(vault));
        bridge.onLock(1, FACE_ETH);
        require(bridge.callbackFaceETH(1) == FACE_ETH, "callback face not recorded");

        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotVault.selector);
        bridge.onUnlock(1);

        _financeDefault();
        vm.prank(address(vault));
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.onUnlock(1);

        _fundBorrower(BORROWER, MAX_PRINCIPAL);
        vm.prank(BORROWER);
        bridge.repay(1, MAX_PRINCIPAL);
        vm.prank(address(vault));
        bridge.onUnlock(1);
        require(bridge.callbackFaceETH(1) == 0, "callback face not cleared");
    }

    /// LTV is the owner's discretionary setting and is locked while USDC is
    /// outstanding: the same 100,000 USDC loan needs more face at a lower LTV
    /// and less at a higher one, and the requirement follows each loan.
    function testRequiredFaceFollowsTheDiscretionaryLtv() public {
        bridge.setLtvBps(2000);
        uint256 loanId = bridge.finance(1, BORROWER, 100_000 * ONE_USDC);
        require(bridge.requiredFaceETH(1) == 250 ether, "20% LTV requirement");

        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.setLtvBps(1000);

        _fundBorrower(BORROWER, 100_000 * ONE_USDC);
        vm.prank(BORROWER);
        bridge.repay(loanId, 100_000 * ONE_USDC);

        bridge.setLtvBps(5000);
        uint256 secondLoan = bridge.finance(1, BORROWER, 100_000 * ONE_USDC);
        require(secondLoan == 2, "second loan");
        require(bridge.requiredFaceETH(1) == 100 ether, "50% LTV requirement");
    }
}
