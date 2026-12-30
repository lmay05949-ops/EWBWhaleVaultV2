// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBWhaleVaultFresh.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBCreditBridge.sol";
import "../contracts/EWBTokenBoundAccount.sol";
import {DeedGateMock} from "./DeedGateMock.sol";

interface VmFinance {
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function etch(address target, bytes calldata code) external;
    function expectRevert() external;
    function expectRevert(bytes4 selector) external;
    function expectPartialRevert(bytes4 selector) external;
}

contract FinMockFeed {
    uint8 public decimals = 8;
    int256 private _answer;
    uint256 private _updatedAt;

    constructor(uint8, int256 answer_, uint256 updatedAt_) {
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

contract FinMockCollection {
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

contract FinMockRegistry {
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

contract FinMockWETH {
    mapping(address => uint256) public balanceOf;

    function setBalance(address who, uint256 amount) external {
        balanceOf[who] = amount;
    }
}

contract FinMockUSDC {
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

/// @dev An oracle with neither interface the bridge knows: no TIER_COUNT() and
///      no getFloorPriceETH().
contract FinBrokenOracle {
    function getETHUSDPrice() external pure returns (uint256) {
        return 152131320601 * 1e10;
    }
}

contract FinBrokenVault {
    address public oracle;

    constructor(address oracle_) {
        oracle = oracle_;
    }

    function getLock(uint256)
        external
        view
        returns (
            uint256[] memory tokenIds,
            uint256 faceValueETH,
            uint256 faceValueUSD,
            uint256 lockedAt,
            uint256 expiresAt,
            bool active,
            string memory purpose
        )
    {
        tokenIds = new uint256[](1);
        tokenIds[0] = 1;
        return (tokenIds, 315 ether, 480_000e8, block.timestamp - 1, block.timestamp + 30 days, true, "broken oracle");
    }

    function tokenTiers(uint256) external pure returns (uint8, bool) {
        return (0, true);
    }

    function calculateFaceValue(uint256[] calldata) external pure returns (uint256, uint256) {
        return (315 ether, 480_000e8);
    }
}

/// @notice End-to-end financing on the real fresh contracts: EWBFloorOracleFresh,
///         EWBWhaleVaultFresh and EWBCreditBridge together (not mocks), with
///         only the collection/registry/WETH/USDC/Chainlink external
///         dependencies mocked. Also covers the bridge's legacy path (existing
///         EWBCreditBridgeTest, 40 tests) and the failure modes the adviser
///         listed.
contract EWBFinanceIntegrationTest {
    VmFinance private constant vm =
        VmFinance(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant OTHER = address(0xB0B);
    address private constant FUNDING = address(0xF00D);
    address private constant BORROWER = address(0xBEEF);

    uint256 private constant NOW = 1_800_000_000;
    uint256 private constant ETH_USD_ANSWER = 152131320601;
    uint256 private constant ETH_USD_18 = ETH_USD_ANSWER * 1e10;
    uint256 private constant EXPIRY = NOW + 365 days;
    uint256 private constant FUNDING_USDC = 1_000_000e6;

    EWBFloorOracleFresh private oracle;
    EWBTokenBoundAccount private implementation;
    EWBWhaleVaultFresh private vault;
    EWBCreditBridge private bridge;

    function setUp() public {
        vm.warp(NOW);
        oracle = new EWBFloorOracleFresh(
            address(new FinMockFeed(8, int256(ETH_USD_ANSWER), NOW))
        );
        implementation = new EWBTokenBoundAccount();
        vault = new EWBWhaleVaultFresh(address(oracle), address(implementation));
        bridge = new EWBCreditBridge();

        vm.etch(COLLECTION, address(new FinMockCollection()).code);
        vm.etch(REGISTRY, address(new FinMockRegistry()).code);
        vm.etch(WETH, address(new FinMockWETH()).code);
        vm.etch(USDC, address(new FinMockUSDC()).code);

        // The agreed floors: EPIC (tier 0) 315 ETH, SUPER_RARE (tier 1) 22 ETH.
        // Tiers 2 and 3 are deliberately left unset for the missing-floor test.
        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);

        FinMockUSDC(USDC).mint(FUNDING, FUNDING_USDC);
        vm.prank(FUNDING);
        FinMockUSDC(USDC).approve(address(bridge), type(uint256).max);

        // The bridge owner is its deployer (this test); the vault owner and the
        // oracle owner are the agreed administrator constant.
        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(USDC);
        bridge.setFundingAddress(FUNDING);
        bridge.setMaxPerLockUsdc(200_000e6);
        DeedGateMock deed = new DeedGateMock();
        deed.setVault(address(vault));
        bridge.setDeedAuthority(address(deed));
        vm.prank(OWNER);
        vault.setCreditBridge(address(bridge));
    }

    function _maxCredit(uint256 faceETH) private pure returns (uint256) {
        uint256 usd18 = (faceETH * ETH_USD_18) / 1e18;
        return (usd18 * 3000 * 1e6) / (10000 * 1e18);
    }

    /// @dev Mint, tier, open and fund the ERC-6551 account, then lock the
    ///      right in the fresh vault.
    function _lockRight(uint256 tokenId, uint8 tier) private returns (uint256 lockId) {
        FinMockCollection(COLLECTION).mintTo(OWNER, tokenId);
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = tokenId;
        tiers[0] = tier;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);

        address account = IERC6551RegistryFresh(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, tokenId
        );
        FinMockWETH(WETH).setBalance(account, _tierFace(tier));
        vm.prank(OWNER);
        lockId = vault.lockMintingRights(ids, "EWB fresh right", EXPIRY);
    }

    function _tierFace(uint8 tier) private pure returns (uint256) {
        if (tier == 0) return 315 ether;
        if (tier == 1) return 22 ether;
        if (tier == 2) return 10 ether;
        return 1 ether;
    }

    function _fundBorrowerRepayment(uint256 amount) private {
        FinMockUSDC(USDC).mint(BORROWER, amount);
        vm.prank(BORROWER);
        FinMockUSDC(USDC).approve(address(bridge), amount);
    }

    // ── The real stack: fresh oracle + fresh vault + bridge together ─────

    function testFinanceTier0Reads315FloorMovesUsdcAndRecordsLoan() public {
        uint256 lockId = _lockRight(1001, 0);
        require(
            bridge.maxCreditForLock(lockId) == _maxCredit(315 ether),
            "tier 0 max credit does not use the 315 ETH floor"
        );

        uint256 loanId = _financeAndCheckTransfer(lockId, 100_000e6);
        require(loanId == 1, "loan id");
        _requireLoanAmounts(loanId, lockId, 100_000e6);
        _requireLoanTerms(loanId, 315 ether);
        require(bridge.outstandingDebt(lockId) == 100_000e6, "outstanding by lock");
        require(bridge.deployedForLock(lockId) > 0, "deployed ETH record");
        require(bridge.requiredFaceETH(lockId) > 0, "required face record");
    }

    function _financeAndCheckTransfer(uint256 lockId, uint256 principal)
        private
        returns (uint256 loanId)
    {
        uint256 borrowerBefore = FinMockUSDC(USDC).balanceOf(BORROWER);
        uint256 fundingBefore = FinMockUSDC(USDC).balanceOf(FUNDING);
        loanId = bridge.finance(lockId, BORROWER, principal);
        require(
            FinMockUSDC(USDC).balanceOf(BORROWER) == borrowerBefore + principal,
            "borrower did not receive USDC"
        );
        require(
            FinMockUSDC(USDC).balanceOf(FUNDING) == fundingBefore - principal,
            "funding address was not debited"
        );
    }

    function _requireLoanAmounts(uint256 loanId, uint256 lockId, uint256 principal)
        private
        view
    {
        (
            uint256 lockOfLoan,
            address borrower,
            uint256 principalUsdc,
            uint256 outstanding,
            uint256 repaid,
            uint256 recovered,
            uint256 writtenOff
        ) = bridge.loanSummary(loanId);
        require(lockOfLoan == lockId && borrower == BORROWER, "loan record");
        require(principalUsdc == principal && outstanding == principal, "loan amounts");
        require(repaid == 0 && recovered == 0 && writtenOff == 0, "loan payment fields");
    }

    function _requireLoanTerms(uint256 loanId, uint256 face) private view {
        (
            uint256 faceETH,
            uint256 faceUSD,
            uint256 fundedAt,
            uint256 dueAt,
            bool closed,
            bool defaulted
        ) = bridge.loanTerms(loanId);
        require(faceETH == face && faceUSD > 0, "loan face snapshot");
        require(fundedAt == NOW && dueAt == EXPIRY, "loan dates");
        require(!closed && !defaulted, "loan flags");
    }

    function testFinanceTier1Reads22FloorAndEnforcesLtv() public {
        uint256 lockId = _lockRight(1002, 1);
        uint256 expected = _maxCredit(22 ether);
        require(
            bridge.maxCreditForLock(lockId) == expected,
            "tier 1 max credit does not use the 22 ETH floor"
        );
        require(expected < _maxCredit(315 ether), "22 ETH cap should be lower than 315 ETH");
        require(bridge.finance(lockId, BORROWER, 10_000e6) == 1, "tier 1 finance");

        uint256 second = _lockRight(1003, 1);
        vm.expectPartialRevert(EWBCreditBridge.AboveLtv.selector);
        bridge.finance(second, BORROWER, expected + 1);
    }

    function testFinanceRevertsOnStaleTierFloor() public {
        uint256 lockId = _lockRight(1004, 0);
        vm.warp(NOW + oracle.manualFloorMaxAge() + 1);
        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        bridge.finance(lockId, BORROWER, 1_000e6);
    }

    function testFinanceRevertsOnMissingTierFloor() public {
        uint256 lockId = _lockRight(1005, 0);

        // Move the token to tier 2, whose floor was never set: the bridge
        // reads tier 2 from the vault and the fresh oracle reverts Unavailable.
        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = 1005;
        tiers[0] = 2;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);

        vm.expectRevert(EWBFloorOracleFresh.Unavailable.selector);
        bridge.finance(lockId, BORROWER, 1_000e6);
    }

    function testFinanceRevertsWithAnOracleMissingBothInterfaces() public {
        FinBrokenOracle brokenOracle = new FinBrokenOracle();
        FinBrokenVault brokenVault = new FinBrokenVault(address(brokenOracle));
        EWBCreditBridge other = new EWBCreditBridge();
        other.setVault(address(brokenVault));
        other.setOracle(address(brokenOracle));
        other.setUsdc(USDC);
        other.setFundingAddress(FUNDING);
        other.setMaxPerLockUsdc(200_000e6);
        DeedGateMock otherDeed = new DeedGateMock();
        otherDeed.setVault(address(brokenVault));
        other.setDeedAuthority(address(otherDeed));

        // Neither TIER_COUNT() (fresh) nor getFloorPriceETH() (legacy) answers.
        vm.expectRevert();
        other.finance(1, BORROWER, 1_000e6);
    }

    function testFinanceRefusesSecondOpenLoanAndAllowsNextRoundAfterRepay() public {
        uint256 lockId = _lockRight(1010, 0);
        uint256 loanId = bridge.finance(lockId, BORROWER, 50_000e6);
        require(loanId == 1, "first loan");

        vm.expectPartialRevert(EWBCreditBridge.LockAlreadyFinanced.selector);
        bridge.finance(lockId, BORROWER, 1_000e6);

        _fundBorrowerRepayment(50_000e6);
        vm.prank(BORROWER);
        bridge.repay(loanId, 50_000e6);
        require(bridge.outstandingDebt(lockId) == 0, "debt after full repay");
        require(bridge.canUnlock(lockId), "canUnlock after repay");

        uint256 secondLoan = bridge.finance(lockId, BORROWER, 10_000e6);
        require(secondLoan == 2, "next round loan");
        require(bridge.outstandingDebt(lockId) == 10_000e6, "new round debt");
    }

    function testSeparateLocksFinancedSeparatelyAndUnlockGuarded() public {
        uint256 right1 = _lockRight(1020, 1);
        uint256 right2 = _lockRight(1021, 0);
        uint256 right3 = _lockRight(1022, 0);

        uint256 loan1 = bridge.finance(right1, BORROWER, 5_000e6);
        uint256 loan2 = bridge.finance(right2, BORROWER, 100_000e6);
        require(loan1 == 1 && loan2 == 2, "separate loans");

        // The observation lock reaches the 730-day-style recorded expiry;
        // unlocked rights still require maturity and zero secured debt. Keep
        // the ETH/USD feed fresh across the warp so the bridge debt read works.
        vm.prank(OWNER);
        oracle.setChainlinkMaxAge(365 days + 1);
        vm.warp(EXPIRY);

        // The unfinanced right unlocks freely after maturity.
        vm.prank(OWNER);
        vault.unlockMintingRights(right3);

        // The financed right stays locked while its debt stands.
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.DebtOutstanding.selector);
        vault.unlockMintingRights(right1);
        vm.expectPartialRevert(EWBCreditBridge.DebtOutstanding.selector);
        bridge.beforeUnlock(right1);

        // Repay right 1 only: right 2's debt still blocks it.
        _fundBorrowerRepayment(5_000e6);
        vm.prank(BORROWER);
        bridge.repay(loan1, 5_000e6);
        vm.prank(OWNER);
        vault.unlockMintingRights(right1);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBWhaleVaultFresh.DebtOutstanding.selector);
        vault.unlockMintingRights(right2);

        require(bridge.outstandingDebt(right1) == 0, "right 1 debt cleared");
        require(bridge.outstandingDebt(right2) == 100_000e6, "right 2 debt stands");
    }

    function testOwnerPermissionsOnTheRealStack() public {
        require(vault.owner() == OWNER, "vault owner");
        require(oracle.OWNER() == OWNER, "oracle owner");
        require(bridge.owner() == address(this), "bridge owner is its deployer");
        require(bridge.whaleVault() == address(vault), "bridge back-pointer");
        require(vault.creditBridge() == address(bridge), "vault bridge pointer");

        vm.prank(OTHER);
        vm.expectRevert(EWBWhaleVaultFresh.NotOwner.selector);
        vault.setTokenTiers(new uint256[](1), new uint8[](1));

        vm.prank(OTHER);
        vm.expectRevert(EWBFloorOracleFresh.NotOwner.selector);
        oracle.setTierFloor(0, 315 ether);
    }
}
