// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "../contracts/EWBV2BondAdapter.sol";

interface VmBond {
    function etch(address target, bytes calldata code) external;
    function prank(address sender) external;
    function expectPartialRevert(bytes4 selector) external;
}

contract BondMockERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function burn(address from, uint256 amount) external {
        balanceOf[from] -= amount;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        if (balanceOf[msg.sender] < amount) return false;
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }
}

contract BondMockVault {
    function getLock(uint256)
        external
        pure
        returns (
            uint256[] memory,
            uint256,
            uint256,
            uint256,
            uint256,
            bool,
            string memory
        )
    {
        uint256[] memory ids = new uint256[](2);
        ids[0] = 636;
        ids[1] = 640;
        return (ids, 630 ether, 0, 1, 0, true, "EWB-V2-Epic-Collateral");
    }

    function tokenIdLocked(uint256) external pure returns (bool) {
        return true;
    }

    function tokenIdToLockId(uint256) external pure returns (uint256) {
        return 2;
    }
}

contract BondMockCollection {
    function ownerOf(uint256) external pure returns (address) {
        return 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    }
}

contract BondMockDebt {
    mapping(address => mapping(address => uint256)) public borrowAllowance;

    function setAllow(address from, address to, uint256 amount) external {
        borrowAllowance[from][to] = amount;
    }
}

contract BondMockPool {
    uint256 public collateralBase;
    uint256 public debtBase;
    uint256 public availableBase;
    uint256 public liqThreshold;

    function set(uint256 c, uint256 d, uint256 a, uint256 t) external {
        collateralBase = c;
        debtBase = d;
        availableBase = a;
        liqThreshold = t;
    }

    function getUserAccountData(address)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256)
    {
        uint256 hf = debtBase == 0
            ? type(uint256).max
            : (collateralBase * liqThreshold / 10000) * 1e18 / debtBase;
        return (collateralBase, debtBase, availableBase, liqThreshold, 8100, hf);
    }

    function supply(address, uint256, address, uint16) external {}

    function withdraw(address, uint256 amount, address) external returns (uint256) {
        return amount;
    }

    function borrow(address asset, uint256 amount, uint256, uint16, address) external {
        BondMockERC20(asset).mint(msg.sender, amount);
        debtBase += amount * 100;
        availableBase -= amount * 100;
    }

    function repay(address asset, uint256 amount, uint256, address) external returns (uint256) {
        BondMockERC20(asset).burn(msg.sender, amount);
        debtBase -= amount * 100;
        return amount;
    }
}

/// @notice Unit tests (mocks, no fork) for the V2 bond adapter: lock check on
///         the observed V2 ABI, 2.0 health-factor floor, delegation check,
///         direct settlement, repayment and default/recovery records.
contract EWBV2BondAdapterTest {
    VmBond private constant vm =
        VmBond(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant V2_VAULT = 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;
    address private constant OTHER = address(0xBEEF);

    EWBV2BondAdapter private adapter;
    BondMockERC20 private usdc;
    BondMockPool private pool;
    BondMockDebt private debt;

    function setUp() public {
        vm.etch(0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4, address(new BondMockCollection()).code);
        vm.etch(0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2, address(new BondMockPool()).code);
        vm.etch(0x72E95b8931767C79bA4EeE721354d6E99a61D004, address(new BondMockDebt()).code);
        vm.etch(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48, address(new BondMockERC20()).code);
        vm.etch(0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2, address(new BondMockERC20()).code);
        vm.etch(V2_VAULT, address(new BondMockVault()).code);

        usdc = BondMockERC20(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);
        pool = BondMockPool(0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2);
        debt = BondMockDebt(0x72E95b8931767C79bA4EeE721354d6E99a61D004);

        adapter = new EWBV2BondAdapter(V2_VAULT, OWNER);
        // 30,000 USD collateral at 84% threshold: supports 10,000 USDC at HF 2.52.
        pool.set(30_000e8, 0, 20_000e8, 8400);
    }

    function testLockOkReadsTheV2Lock() public {
        (bool ok, uint256 face) = adapter.lockOk();
        require(ok, "lock not recognised");
        require(face == 630 ether, "face is not the recorded 630 ETH");
    }

    function testBorrowSettlesToOwnerAtHealthFactorTwo() public {
        uint256 hf = adapter.projectedHealthFactor(address(adapter), 10_000e6);
        require(hf >= 2e18, "projected health factor below 2.0");
        vm.prank(OWNER);
        adapter.borrow(10_000e6, address(adapter));
        require(usdc.balanceOf(OWNER) == 10_000e6, "USDC not settled to the owner wallet");
        require(adapter.outstandingUsdc() == 10_000e6, "outstanding not recorded");
    }

    function testHealthFactorFloorTwoRejects() public {
        pool.set(20_000e8, 0, 20_000e8, 8400); // 20,000 x 0.84 / 10,000 = 1.68
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBV2BondAdapter.HealthFactorTooLow.selector);
        adapter.borrow(10_000e6, address(adapter));
    }

    function testDelegatorNeedsAllowanceAndCapacity() public {
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBV2BondAdapter.DelegationMissing.selector);
        adapter.borrow(10_000e6, OTHER);
        debt.setAllow(OTHER, address(adapter), 10_000e6);
        vm.prank(OWNER);
        adapter.borrow(10_000e6, OTHER);
        require(usdc.balanceOf(OWNER) == 10_000e6, "delegated draw not settled");
        require(adapter.lastBorrower() == OTHER, "borrower not recorded");
    }

    function testWithdrawCollateralWithNoDebt() public {
        vm.prank(OWNER);
        adapter.withdrawCollateral(1 ether);
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBV2BondAdapter.NotOwner.selector);
        adapter.withdrawCollateral(1 ether);
    }

    function testOwnerOnlyAndZeroAmount() public {
        vm.prank(OTHER);
        vm.expectPartialRevert(EWBV2BondAdapter.NotOwner.selector);
        adapter.borrow(10_000e6, address(adapter));
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBV2BondAdapter.ZeroAmount.selector);
        adapter.borrow(0, address(adapter));
    }

    function testRepayAndDefaultRecoveryRecords() public {
        vm.prank(OWNER);
        adapter.borrow(10_000e6, address(adapter));
        usdc.mint(address(adapter), 10_000e6);
        vm.prank(OWNER);
        adapter.repay(4_000e6, address(adapter));
        require(adapter.outstandingUsdc() == 6_000e6, "part repayment wrong");
        vm.prank(OWNER);
        adapter.markDefault();
        vm.prank(OWNER);
        adapter.recordRecovery(6_000e6);
        require(adapter.outstandingUsdc() == 0, "recovery not recorded");
        require(adapter.defaulted(), "default not recorded");
    }
}
