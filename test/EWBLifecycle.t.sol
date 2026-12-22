// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBWhaleVaultLifecycle.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBCreditBridge.sol";
import "../contracts/EWBTokenBoundAccount.sol";

interface VmLifecycle {
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function chainId(uint256 chainId) external;
    function etch(address target, bytes calldata code) external;
    function deal(address who, uint256 balance) external;
    function expectPartialRevert(bytes4 selector) external;
}

interface IERC20LifecycleTest {
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

contract LifeMockFeed {
    uint8 public decimals = 8;
    int256 private _answer;
    uint256 private _updatedAt;

    constructor(uint8, int256 answer_, uint256 updatedAt_) {
        _answer = answer_;
        _updatedAt = updatedAt_;
    }

    function set(int256 answer_, uint256 updatedAt_) external {
        _answer = answer_;
        _updatedAt = updatedAt_;
    }

    function latestRoundData()
        external
        view
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (1, _answer, _updatedAt, _updatedAt, 1);
    }
}

contract LifeMockCollection {
    mapping(uint256 => address) private _owners;

    function mintTo(address to, uint256 tokenId) external {
        _owners[tokenId] = to;
    }

    function ownerOf(uint256 tokenId) external view returns (address) {
        address holder = _owners[tokenId];
        if (holder == address(0)) revert("nonexistent token");
        return holder;
    }
}

contract LifeMockRegistry {
    function _initCode(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) private pure returns (bytes memory) {
        return abi.encodePacked(
            hex"3d60ad80600a3d3981f3",
            hex"363d3d373d3d3d363d73",
            implementation,
            hex"5af43d82803e903d91602b57fd5bf3",
            abi.encode(salt, chainId, tokenContract, tokenId)
        );
    }

    function _salt(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) private pure returns (bytes32) {
        return keccak256(abi.encode(implementation, salt, chainId, tokenContract, tokenId));
    }

    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) public view returns (address) {
        bytes32 hash = keccak256(_initCode(implementation, salt, chainId, tokenContract, tokenId));
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff),
                            address(this),
                            _salt(implementation, salt, chainId, tokenContract, tokenId),
                            hash
                        )
                    )
                )
            )
        );
    }

    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address addr) {
        addr = account(implementation, salt, chainId, tokenContract, tokenId);
        if (addr.code.length != 0) return addr;
        bytes memory init = _initCode(implementation, salt, chainId, tokenContract, tokenId);
        bytes32 derived = _salt(implementation, salt, chainId, tokenContract, tokenId);
        address created;
        assembly {
            created := create2(0, add(init, 0x20), mload(init), derived)
        }
        require(created == addr, "registry: create2 mismatch");
    }
}

contract LifeMockUSDC {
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

contract LifeBadBoundAccount {
    function token() external pure returns (uint256, address, uint256) {
        return (1, address(0xBEEF), 1);
    }
}

/// @notice Regression tests for the lifecycle vault (deep dive 2):
///         early unlock refused; 730-day term invariant; extension extends the
///         collateral expiry safely; NFT transfer leaves the lock active;
///         wrong account refused; recovery below debt leaves the residual;
///         recovery above debt records the excess; pause keeps protections
///         and blocks new risk; repeated repayment and liquidation do not
///         double credit; unauthorized write-off reverts; ERC-6551 account
///         lien protects the native ETH during debt.
contract EWBLifecycleTest {
    VmLifecycle private constant vm =
        VmLifecycle(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant OTHER = address(0x0BAD);
    address private constant FUNDING = address(0xF00D);
    address private constant BORROWER = address(0xBEEF);

    uint256 private constant NOW = 1_800_000_000;
    uint256 private constant ETH_USD_ANSWER = 152131320601;
    uint256 private constant LOCK_TERM = 730 days;

    LifeMockFeed private feed;
    EWBFloorOracleFresh private oracle;
    EWBTokenBoundAccount private implementation;
    EWBWhaleVaultLifecycle private vault;
    EWBCreditBridge private bridge;

    function setUp() public {
        vm.chainId(1);
        vm.warp(NOW);
        feed = new LifeMockFeed(8, int256(ETH_USD_ANSWER), NOW);
        oracle = new EWBFloorOracleFresh(address(feed));
        implementation = new EWBTokenBoundAccount();
        vault = new EWBWhaleVaultLifecycle(address(oracle), address(implementation));
        bridge = new EWBCreditBridge();

        vm.etch(COLLECTION, address(new LifeMockCollection()).code);
        vm.etch(REGISTRY, address(new LifeMockRegistry()).code);
        vm.etch(USDC, address(new LifeMockUSDC()).code);

        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);

        LifeMockUSDC(USDC).mint(FUNDING, 1_000_000e6);
        vm.prank(FUNDING);
        IERC20LifecycleTest(USDC).approve(address(bridge), type(uint256).max);

        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(USDC);
        bridge.setFundingAddress(FUNDING);
        bridge.setMaxPerLockUsdc(200_000e6);
        bridge.setTermSeconds(730 days);
        vm.prank(OWNER);
        vault.setCreditBridge(address(bridge));
    }

    function _tierFace(uint8 tier) private pure returns (uint256) {
        if (tier == 0) return 315 ether;
        if (tier == 1) return 22 ether;
        return 1 ether;
    }

    function _reserveBind(uint256 tokenId, uint8 tier, uint256 expiry)
        private
        returns (uint256 lockId)
    {
        vm.prank(OWNER);
        lockId = vault.reserveRight(tier, "EWB right", expiry);
        LifeMockCollection(COLLECTION).mintTo(OWNER, tokenId);
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = tokenId;
        tiers[0] = tier;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        address account = LifeMockRegistry(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, tokenId
        );
        vm.deal(account, _tierFace(tier));
        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account)).setLien(
            address(vault), uint128(_tierFace(tier))
        );
        vm.prank(OWNER);
        vault.bindRight(lockId, tokenId);
    }

    function _payBridge(uint256 amount) private {
        LifeMockUSDC(USDC).mint(BORROWER, amount);
        vm.prank(BORROWER);
        IERC20LifecycleTest(USDC).approve(address(bridge), amount);
    }

    function _refreshFloors() private {
        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);
    }

    // ── 730-day term invariant ────────────────────────────────────────

    function testEarlyUnlockRevertsAndUnlockAfterTerm() public {
        uint256 lockId = _reserveBind(4283, 1, 0);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Bound, "bound");

        uint256 loanId = bridge.finance(lockId, BORROWER, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed, "financed");
        (, , , , , , uint256 claim, uint256 recordLoan, uint256 dueAt) = vault.claimOf(lockId);
        require(recordLoan == loanId && claim == 10_000e6, "loan reported to the vault");
        require(dueAt == NOW + LOCK_TERM, "due date");

        _payBridge(10_000e6);
        vm.prank(BORROWER);
        bridge.repay(loanId, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Repaid, "repaid");

        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);

        (, uint256 faceETH,,, uint256 expiresAt, bool active,) = vault.getLock(lockId);
        require(faceETH == 22 ether && active && expiresAt == NOW + LOCK_TERM, "bound expiry");

        // Administrator's early unlock attempt reverts even after full repay.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotElapsed.selector);
        vault.unlockMintingRights(lockId);

        vm.warp(NOW + LOCK_TERM);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlocked");
        require(vault.totalLockedFaceETH() == 0, "total face released");
        require(!vault.isMintingRightLocked(4283), "token freed");
    }

    // A bound right that is never borrowed can still be released after the
    // 730-day term governs the bound right: no loan, no debt, its own ETH in
    // place and its lien released (the vault may release the lien while Bound).
    function testBoundLockUnlocksAfterTermWithoutBorrowing() public {
        uint256 lockId = _reserveBind(5283, 1, 0);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Bound, "bound");
        require(bridge.outstandingDebt(lockId) == 0, "a loan was recorded");
        address account = vault.tokenAccount(5283);

        // Before the term has run the bound right cannot be unlocked, borrowed or not.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotElapsed.selector);
        vault.unlockMintingRights(lockId);

        // After the term the lien still blocks it until the vault releases it.
        vm.warp(NOW + LOCK_TERM);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LienStillSet.selector);
        vault.unlockMintingRights(lockId);

        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        require(
            EWBTokenBoundAccount(payable(account)).lienETH() == 0,
            "the lien was not released while bound"
        );

        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlocked");
        require(!vault.isMintingRightLocked(5283), "token freed");
        require(vault.totalLockedFaceETH() == 0, "face released");
        require(account.balance == 22 ether, "the backing moved");
    }

    // The vault cannot release the ETH lien while a secured obligation
    // remains: refused while Financed and while Defaulted; allowed after
    // full repayment and while Bound (never borrowed).
    function testAccountLienReleaseRefusedWhileObligationsStand() public {
        uint256 lockId = _reserveBind(5920, 1, 0);
        uint256 secondLock = _reserveBind(5921, 1, 0);
        address account = vault.tokenAccount(5920);
        address secondAccount = vault.tokenAccount(5921);

        uint256 loanId = bridge.finance(lockId, BORROWER, 10_000e6);
        bridge.finance(secondLock, BORROWER, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed, "financed");
        require(vault.stateOf(secondLock) == EWBWhaleVaultLifecycle.State.Financed, "second financed");

        // While Financed the lien cannot be released early.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.releaseAccountLien(lockId);
        require(
            EWBTokenBoundAccount(payable(account)).lienETH() == 22 ether,
            "the lien dropped while financed"
        );

        // Repay the first loan in full: no secured obligation remains, so the
        // vault may release that lien, and only that one.
        _payBridge(10_000e6);
        vm.prank(BORROWER);
        bridge.repay(loanId, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Repaid, "repaid");

        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        require(
            EWBTokenBoundAccount(payable(account)).lienETH() == 0,
            "the lien was not released after repay"
        );
        require(
            EWBTokenBoundAccount(payable(secondAccount)).lienETH() == 22 ether,
            "the second lien was cleared by the first release"
        );

        // An overdue defaulted loan keeps its lien while the claim stands.
        vm.warp(NOW + LOCK_TERM + 1);
        vm.prank(address(bridge));
        vault.recordDefault(secondLock);
        require(vault.stateOf(secondLock) == EWBWhaleVaultLifecycle.State.Defaulted, "defaulted");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.releaseAccountLien(secondLock);
        require(
            EWBTokenBoundAccount(payable(secondAccount)).lienETH() == 22 ether,
            "the lien dropped while defaulted"
        );
    }

    // The bridge caps the maturity at the lock's expiry: financing after
    // binding never outlives the collateral even with a term equal to the
    // lock term, so the draw succeeds with dueAt == expiresAt.
    function testFinanceCapsMaturityAtCollateralExpiry() public {
        uint256 lockId = _reserveBind(5919, 0, 0);
        vm.warp(NOW + 1 days);
        feed.set(int256(ETH_USD_ANSWER), NOW + 1 days);

        (, , , , uint256 expiresAt,,) = vault.getLock(lockId);
        require(expiresAt == NOW + LOCK_TERM, "bound expiry");
        // now + 730 days would be past the bound expiry; the bridge caps it.
        uint256 loanId = bridge.finance(lockId, BORROWER, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed, "financed");
        (, , , , , , , uint256 recordedLoan, uint256 dueAt) = vault.claimOf(lockId);
        require(recordedLoan == loanId && dueAt == expiresAt, "due date is not capped at expiry");

        // The vault itself still refuses a due date beyond expiresAt.
        uint256 second = _reserveBind(6037, 0, 0);
        (, , , , uint256 secondExpiry,,) = vault.getLock(second);
        vm.prank(address(bridge));
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LoanOutlivesCollateral.selector);
        vault.reportFinancing(second, 77, 1_000e6, secondExpiry + 1);
    }

    // The claim is limited: only the agreed owner wallet may receive it, only
    // up to the recorded lien, and only up to the outstanding obligation at
    // the oracle price. The surplus stays in the account.
    function testClaimLimitedToObligationAndOwner() public {
        uint256 lockId = _reserveBind(5250, 1, 0); // 22 ETH face, 22 ETH in the account
        address account = vault.tokenAccount(5250);

        uint256 loanId = bridge.finance(lockId, BORROWER, 10_000e6);
        vm.warp(NOW + LOCK_TERM + 1);
        bridge.markDefault(loanId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Defaulted, "defaulted");

        // A stale price read reverts: the obligation cannot be valued as zero.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBFloorOracleFresh.Unavailable.selector);
        vault.claimAccountLien(lockId, OWNER, 1 ether, "");
        feed.set(int256(ETH_USD_ANSWER), NOW + LOCK_TERM + 1);

        // Only the agreed owner wallet may receive the recovery.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.UnauthorisedRecipient.selector);
        vault.claimAccountLien(lockId, OTHER, 1 ether, "");

        // Above the outstanding obligation (10,000 USDC ~ 6.57 ETH): refused.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.AboveObligation.selector);
        vault.claimAccountLien(lockId, OWNER, 10 ether, "");

        vm.prank(OWNER);
        vault.claimAccountLien(lockId, OWNER, 6 ether, "");
        require(address(account).balance == 16 ether, "surplus kept by the account");
        require(
            EWBTokenBoundAccount(payable(account)).lienETH() == 0,
            "the lien was not released by the claim"
        );

        // The lien is gone: a second claim is refused.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LienNotSet.selector);
        vault.claimAccountLien(lockId, OWNER, 1 ether, "");
    }

    function testClaimLimitedToRecordedLien() public {
        uint256 lockId = _reserveBind(5251, 1, 0); // 22 ETH face, 22 ETH lien
        address account = vault.tokenAccount(5251);
        vm.deal(account, 24 ether); // 2 ETH extra stays above the lien

        uint256 loanId = bridge.finance(lockId, BORROWER, 10_000e6);
        vm.warp(NOW + LOCK_TERM + 1);
        bridge.markDefault(loanId);
        // The price falls so the 10,000 USDC obligation is ~100 ETH, now
        // above the 22 ETH recorded lien.
        feed.set(int256(100e8), NOW + LOCK_TERM + 1);

        // 23 ETH is within the obligation (~100 ETH) but above the 22 ETH lien.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.AboveLien.selector);
        vault.claimAccountLien(lockId, OWNER, 23 ether, "");

        vm.prank(OWNER);
        vault.claimAccountLien(lockId, OWNER, 22 ether, "");
        require(account.balance == 2 ether, "surplus kept by the account");
    }

    function testExtensionExtendsCollateralExpirySafely() public {
        uint256 lockId = _reserveBind(6037, 0, 0);
        bridge.finance(lockId, BORROWER, 10_000e6);
        (, , , , uint256 expiresAt,,) = vault.getLock(lockId);
        require(expiresAt == NOW + LOCK_TERM, "initial expiry");

        uint256 newDue = expiresAt + 30 days;
        vm.prank(OWNER);
        vault.extendLoan(lockId, newDue);
        (uint256[] memory ids, uint256 faceETH, , , uint256 extendedExpiry, bool active,) =
            vault.getLock(lockId);
        require(ids.length == 1 && faceETH == 315 ether && active, "lock kept");
        require(extendedExpiry == newDue, "collateral expiry extended with the loan");
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed, "still financed");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.InvalidDueAt.selector);
        vault.extendLoan(lockId, newDue);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.AboveMaxTerm.selector);
        vault.extendLoan(lockId, NOW + LOCK_TERM + LOCK_TERM + 1);
    }

    // ── NFT transfer during debt ─────────────────────────────────────

    function testNftTransferDuringDebtLeavesLockActive() public {
        uint256 lockId = _reserveBind(5001, 0, 0);
        uint256 loanId = bridge.finance(lockId, BORROWER, 100_000e6);

        // The NFT moves to another holder while the debt stands.
        LifeMockCollection(COLLECTION).mintTo(OTHER, 5001);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed, "still financed");
        (, , , , , bool active,) = vault.getLock(lockId);
        require(active && vault.isMintingRightLocked(5001), "lock remains active");
        (, , , , , , uint256 claim, uint256 recordLoan,) = vault.claimOf(lockId);
        require(claim == 100_000e6 && recordLoan == loanId, "claim unchanged by transfer");

        _payBridge(100_000e6);
        vm.prank(BORROWER);
        bridge.repay(loanId, 100_000e6);
        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        vm.warp(NOW + LOCK_TERM);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlocked");
    }

    // ── Binding and the ERC-6551 account ─────────────────────────────

    function testBindingRequiresDeployedAndBoundAccount() public {
        LifeMockCollection(COLLECTION).mintTo(OWNER, 5100);
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = 5100;
        tiers[0] = 1;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(1, "EWB right", 0);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.AccountNotDeployed.selector);
        vault.bindRight(lockId, 5100);

        // A wrong account implementation's token() does not bind.
        LifeBadBoundAccount bad = new LifeBadBoundAccount();
        EWBWhaleVaultLifecycle badVault =
            new EWBWhaleVaultLifecycle(address(oracle), address(bad));
        vm.prank(OWNER);
        badVault.setTokenTiers(ids, tiers);
        vm.prank(OWNER);
        uint256 badLock = badVault.reserveRight(1, "EWB right", 0);
        LifeMockRegistry(REGISTRY).createAccount(address(bad), bytes32(0), 1, COLLECTION, 5100);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.AccountNotBound.selector);
        badVault.bindRight(badLock, 5100);
    }

    function testBindingRefusesShortBacking() public {
        LifeMockCollection(COLLECTION).mintTo(OWNER, 5110);
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = 5110;
        tiers[0] = 0;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(0, "EWB right", 0);
        address account = LifeMockRegistry(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, 5110
        );
        vm.deal(account, 314 ether);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.BackingMoved.selector);
        vault.bindRight(lockId, 5110);
    }

    // ── Default, recovery and write-off accounting ───────────────────

    function testRecoveryBelowDebtLeavesResidualClaim() public {
        uint256 lockId = _reserveBind(5200, 0, 0);
        vm.prank(address(bridge));
        vault.reportFinancing(lockId, 1, 100_000e6, NOW + LOCK_TERM);
        vm.warp(NOW + LOCK_TERM + 1);

        vm.prank(address(bridge));
        vault.recordDefault(lockId);
        vm.prank(OWNER);
        vault.recordRecovery(lockId, 40_000e6, keccak256("recovery-1"));
        (, , , uint256 recoveredUsdc,,, uint256 claim,,) = vault.claimOf(lockId);
        require(recoveredUsdc == 40_000e6 && claim == 60_000e6, "residual claim kept");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.ClaimOutstanding.selector);
        vault.resolveLock(lockId);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.unlockMintingRights(lockId);

        vm.prank(OWNER);
        vault.recordRecovery(lockId, 60_000e6, keccak256("recovery-2"));
        vm.prank(OWNER);
        vault.resolveLock(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Resolved, "resolved");

        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlocked");
    }

    function testRecoveryAboveDebtRecordsExcess() public {
        uint256 lockId = _reserveBind(5300, 1, 0);
        vm.prank(address(bridge));
        vault.reportFinancing(lockId, 1, 10_000e6, NOW + LOCK_TERM);
        vm.warp(NOW + LOCK_TERM + 1);

        vm.prank(address(bridge));
        vault.recordDefault(lockId);
        vm.prank(OWNER);
        vault.recordRecovery(lockId, 12_000e6, keccak256("excess-recovery"));
        (, , , uint256 recoveredUsdc,, uint256 excessUsdc, uint256 claim,,) =
            vault.claimOf(lockId);
        require(recoveredUsdc == 10_000e6 && excessUsdc == 2_000e6, "excess recorded apart");
        require(claim == 0, "claim cleared");

        vm.prank(OWNER);
        vault.resolveLock(lockId);
        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlocked");
    }

    function testWriteOffIsNotRepaymentAndUnlocksOnlyAfterResolve() public {
        uint256 lockId = _reserveBind(5600, 0, 0);
        vm.prank(address(bridge));
        vault.reportFinancing(lockId, 1, 100_000e6, NOW + LOCK_TERM);
        vm.warp(NOW + LOCK_TERM + 1);

        vm.prank(address(bridge));
        vault.recordDefault(lockId);
        vm.prank(OWNER);
        vault.recordWriteOff(lockId, 100_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Defaulted, "not repaid");
        (, , uint256 repaidUsdc,, uint256 writtenOffUsdc,, uint256 claim,,) =
            vault.claimOf(lockId);
        require(repaidUsdc == 0 && writtenOffUsdc == 100_000e6 && claim == 0, "write-off apart");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.unlockMintingRights(lockId);

        vm.prank(OWNER);
        vault.resolveLock(lockId);
        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlocked");
    }

    // ── Pause and repeat guards ─────────────────────────────────────

    function testPauseBlocksNewRiskOnly() public {
        uint256 lockId = _reserveBind(5700, 1, 0);
        bridge.finance(lockId, BORROWER, 10_000e6);

        vm.prank(OWNER);
        vault.pause();
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.ContractPaused.selector);
        vault.reserveRight(0, "new risk", 0);

        _payBridge(10_000e6);
        vm.prank(BORROWER);
        bridge.repay(1, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Repaid, "repay while paused");
        vm.prank(OWNER);
        vault.releaseAccountLien(lockId);
        vm.warp(NOW + LOCK_TERM);
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked, "unlock while paused");
    }

    function testRepeatedRepaymentLiquidationAndUnauthorizedWriteOff() public {
        uint256 lockId = _reserveBind(5800, 0, 0);
        bridge.finance(lockId, BORROWER, 100_000e6);
        _payBridge(100_000e6);
        vm.prank(BORROWER);
        bridge.repay(1, 60_000e6);
        vm.prank(BORROWER);
        bridge.repay(1, 40_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Repaid, "repaid");

        // A repeated repayment report is refused: no double credit.
        vm.prank(address(bridge));
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.reportRepayment(lockId, 1);
        (, , uint256 repaidUsdc,,,, uint256 claim,,) = vault.claimOf(lockId);
        require(repaidUsdc == 100_000e6 && claim == 0, "no double credit");

        // Default and recovery replay protection.
        _refreshFloors();
        uint256 second = _reserveBind(5801, 1, 0);
        bridge.finance(second, BORROWER, 10_000e6);
        vm.warp(NOW + 2 * LOCK_TERM + 2);
        vm.prank(address(bridge));
        vault.recordDefault(second);
        vm.prank(address(bridge));
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.recordDefault(second);
        vm.prank(OWNER);
        vault.recordRecovery(second, 1_000e6, keccak256("same-ref"));
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.DuplicateRecoveryRef.selector);
        vault.recordRecovery(second, 1_000e6, keccak256("same-ref"));

        vm.prank(OTHER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.NotGuardian.selector);
        vault.recordWriteOff(second, 1_000e6);
        // Default is recorded only by the wired bridge, never by a stranger
        // and never by the guardian on its own.
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.NotBridge.selector);
        vault.recordDefault(second);
        vm.prank(address(bridge));
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LockNotInState.selector);
        vault.recordDefault(second);
    }

    // ── ERC-6551 account lien boundary ─────────────────────────────

    function testAccountLienKeepsEthForTheLender() public {
        uint256 lockId = _reserveBind(5900, 1, 0);
        address account = vault.tokenAccount(5900);

        // Any holder (including after an NFT transfer) cannot drop the ETH
        // below the lien through execute.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBTokenBoundAccount.LienProtected.selector);
        EWBTokenBoundAccount(payable(account)).execute(address(0xBEEF), 1 ether, "", 0);
        LifeMockCollection(COLLECTION).mintTo(OTHER, 5900);
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBTokenBoundAccount.LienProtected.selector);
        EWBTokenBoundAccount(payable(account)).execute(address(0xBEEF), 1 ether, "", 0);

        // Default; the lender takes its lien from the account as native ETH,
        // limited to the outstanding obligation and to the agreed owner wallet.
        uint256 loanId = bridge.finance(lockId, BORROWER, 10_000e6);
        vm.warp(NOW + LOCK_TERM + 1);
        bridge.markDefault(loanId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Defaulted, "defaulted");
        feed.set(int256(ETH_USD_ANSWER), NOW + LOCK_TERM + 1);

        vm.deal(OWNER, 0);
        vm.prank(OWNER);
        vault.claimAccountLien(lockId, OWNER, 6 ether, "");
        require(address(OWNER).balance == 6 ether, "lender recovered ETH");
        require(account.balance == 16 ether, "surplus left in the account");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.LienNotSet.selector);
        vault.releaseAccountLien(lockId);

        // The bridge writes off and resolves; then the unlock is allowed
        // because the lien has been claimed and the debt is resolved.
        bridge.writeOff(loanId);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Resolved, "resolved");
        vm.prank(OWNER);
        vault.unlockMintingRights(lockId);
        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Unlocked,
            "unlocked after the lien is claimed"
        );
    }

    // ── bindAndFinance: the bind and the loan in one transaction ──────

    function _prepareReserved(uint256 tokenId, uint8 tier) private returns (uint256 lockId) {
        vm.prank(OWNER);
        lockId = vault.reserveRight(tier, "EWB right", 0);
        LifeMockCollection(COLLECTION).mintTo(OWNER, tokenId);
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = tokenId;
        tiers[0] = tier;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        address account = LifeMockRegistry(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, tokenId
        );
        vm.deal(account, _tierFace(tier));
        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account)).setLien(
            address(vault), uint128(_tierFace(tier))
        );
    }

    // The owner binds and finances in one transaction: the vault calls the
    // bridge's finance, which reports back to the vault. The 730-day term is
    // unchanged and the due date equals the bound expiry.
    function testBindAndFinanceBindsAndLendsInOneTransaction() public {
        uint256 lockId = _prepareReserved(5151, 1);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Reserved, "reserved");

        vm.prank(OWNER);
        vault.bindAndFinance(lockId, 5151, BORROWER, 10_000e6);

        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed,
            "bound and financed in one transaction"
        );
        (, , , , , , uint256 claim, uint256 recordLoan, uint256 dueAt) = vault.claimOf(lockId);
        require(recordLoan == 1 && claim == 10_000e6, "loan reported to the vault");
        require(dueAt == NOW + LOCK_TERM, "due date equals the 730-day bound expiry");
        (, uint256 faceETH,,, uint256 expiresAt, bool active,) = vault.getLock(lockId);
        require(faceETH == 22 ether && active && expiresAt == NOW + LOCK_TERM, "bound expiry");
        require(dueAt == expiresAt, "the loan does not outlive the collateral");
        require(vault.tokenIdLocked(5151) && vault.tokenIdToLockId(5151) == lockId, "token linked");
        require(LifeMockUSDC(USDC).balanceOf(BORROWER) == 10_000e6, "borrower paid");
        require(bridge.outstandingDebt(lockId) == 10_000e6, "debt recorded on the bridge");
        require(bridge.vault() == address(vault), "the vault stays the bridge's vault");

        // The owner's own finance route is still refused for the same lock
        // while the loan is open, and a stranger is not allowed the vault's
        // route either.
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBCreditBridge.NotOwner.selector);
        bridge.finance(lockId, BORROWER, 1e6);
    }

    // A failing finance reverts the bind with it: the right stays Reserved,
    // the token is not locked and no lock link is recorded.
    function testBindAndFinanceRevertsTheBindWhenFinanceFails() public {
        uint256 lockId = _prepareReserved(5152, 1);

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBCreditBridge.ZeroAddress.selector);
        vault.bindAndFinance(lockId, 5152, address(0), 10_000e6);

        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Reserved,
            "the bind reverted with the finance"
        );
        require(!vault.tokenIdLocked(5152), "the token is not locked");
        require(vault.tokenIdToLockId(5152) == 0, "no lock link recorded");
        require(bridge.outstandingDebt(lockId) == 0, "no debt recorded");
        (uint256[] memory idsAfter,,,,,,) = vault.getLock(lockId);
        require(idsAfter.length == 0, "the lock holds no token");
    }

    // Only the owner may call bindAndFinance, and the bridge's owner still
    // holds the plain finance route.
    function testBindAndFinanceIsOwnerOnlyAndPaused() public {
        uint256 lockId = _prepareReserved(5153, 1);

        vm.prank(OTHER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.NotOwner.selector);
        vault.bindAndFinance(lockId, 5153, BORROWER, 10_000e6);

        vm.prank(OWNER);
        vault.pause();
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultLifecycle.ContractPaused.selector);
        vault.bindAndFinance(lockId, 5153, BORROWER, 10_000e6);
        vm.prank(OWNER);
        vault.unpause();

        vm.prank(OWNER);
        vault.bindAndFinance(lockId, 5153, BORROWER, 10_000e6);
        require(vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed, "financed");
    }
}
