// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface VmOriginationFork {
    function skip(bool skipTest) external;
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function deal(address account, uint256 newBalance) external;
    function prank(address sender) external;
    function startPrank(address sender) external;
    function stopPrank() external;
    function expectRevert() external;
}

interface IOrigErc20 {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address recipient, uint256 amount) external returns (bool);
}

interface IOrigWeth is IOrigErc20 {
    function deposit() external payable;
    function withdraw(uint256 amount) external;
}

interface IOrigPool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf) external;
    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf) external returns (uint256);
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);
    function getUserAccountData(address user)
        external
        view
        returns (
            uint256 totalCollateralBase,
            uint256 totalDebtBase,
            uint256 availableBorrowsBase,
            uint256 currentLiquidationThreshold,
            uint256 ltv,
            uint256 healthFactor
        );
}

interface IOrigDebtToken {
    function approveDelegation(address delegatee, uint256 amount) external;
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}

/// Mainnet fork simulation of the two origination routes, against the live Aave V3
/// contracts. Route A: an owner-funded account supplies WETH and borrows USDC for
/// itself. Route B: a funded delegator supplies WETH, delegates to a delegatee that
/// borrows on its behalf, and the delegatee forwards the USDC to Ballet. Both routes
/// repay and withdraw. Nothing in these tests touches the EWB vault contracts or
/// moves real funds: the fork is read-only outside its own snapshot.
contract EWBOriginationRoutesFork {
    VmOriginationFork private constant vm = VmOriginationFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant DEBT_USDC = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address constant AWETH = 0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8;
    address constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;

    uint256 constant USDC_AMOUNT = 10_000e6;
    uint256 constant WETH_SUPPLY = 27 ether;
    uint256 constant MIN_HEALTH = 1.5e18;

    address private constant FUNDED_OWNER = address(0xA11CE001);
    address private constant DELEGATOR = address(0xB0B00002);
    address private constant DELEGATEE = address(0xDE1E6A7EE);

    function setUp() public {
        string memory rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("ETH_RPC_URL", string(""));
        if (bytes(rpc).length == 0) { vm.skip(true); return; }
        uint256 blockNumber = vm.envOr("FORK_BLOCK_NUMBER", uint256(26706000));
        vm.createSelectFork(rpc, blockNumber);
    }

    function _supplyWeth(address account) private {
        vm.deal(account, 100 ether);
        vm.startPrank(account);
        IOrigWeth(WETH).deposit{value: WETH_SUPPLY}();
        require(IOrigWeth(WETH).approve(POOL, WETH_SUPPLY), "WETH approve failed");
        IOrigPool(POOL).supply(WETH, WETH_SUPPLY, account, 0);
        vm.stopPrank();
    }

    function test_RouteA_OwnerFundedDirectBorrow() public {
        _supplyWeth(FUNDED_OWNER);

        (, , uint256 availBefore, , , ) = IOrigPool(POOL).getUserAccountData(FUNDED_OWNER);
        require(availBefore > 0, "no borrowing power after supply");
        require(IOrigErc20(AWETH).balanceOf(FUNDED_OWNER) > 0, "aWETH collateral missing");

        vm.prank(FUNDED_OWNER);
        IOrigPool(POOL).borrow(USDC, USDC_AMOUNT, 2, 0, FUNDED_OWNER);

        require(IOrigErc20(USDC).balanceOf(FUNDED_OWNER) >= USDC_AMOUNT, "USDC not received by the owner");
        require(IOrigDebtToken(DEBT_USDC).balanceOf(FUNDED_OWNER) >= USDC_AMOUNT, "debt not booked on the owner");

        (, uint256 debtAfter, , , , uint256 healthAfter) = IOrigPool(POOL).getUserAccountData(FUNDED_OWNER);
        require(debtAfter > 0, "no debt after borrow");
        require(healthAfter >= MIN_HEALTH, "health factor below 1.5 after borrow");

        vm.startPrank(FUNDED_OWNER);
        require(IOrigErc20(USDC).approve(POOL, type(uint256).max), "USDC approve failed");
        IOrigPool(POOL).repay(USDC, type(uint256).max, 2, FUNDED_OWNER);
        vm.stopPrank();

        (, uint256 debtAfterRepay, , , , ) = IOrigPool(POOL).getUserAccountData(FUNDED_OWNER);
        require(debtAfterRepay == 0, "debt remains after full repayment");

        vm.prank(FUNDED_OWNER);
        IOrigPool(POOL).withdraw(WETH, type(uint256).max, FUNDED_OWNER);
        require(IOrigErc20(AWETH).balanceOf(FUNDED_OWNER) == 0, "collateral remains after withdrawal");
    }

    function test_RouteB_DelegatedBorrowForwardedToBallet() public {
        _supplyWeth(DELEGATOR);

        vm.prank(DELEGATOR);
        IOrigDebtToken(DEBT_USDC).approveDelegation(DELEGATEE, USDC_AMOUNT);
        require(
            IOrigDebtToken(DEBT_USDC).borrowAllowance(DELEGATOR, DELEGATEE) == USDC_AMOUNT,
            "delegation allowance not recorded"
        );

        uint256 balletBefore = IOrigErc20(USDC).balanceOf(BALLET);

        vm.prank(DELEGATEE);
        IOrigPool(POOL).borrow(USDC, USDC_AMOUNT, 2, 0, DELEGATOR);

        require(IOrigErc20(USDC).balanceOf(DELEGATEE) >= USDC_AMOUNT, "USDC not received by the delegatee");
        require(IOrigDebtToken(DEBT_USDC).balanceOf(DELEGATOR) >= USDC_AMOUNT, "debt not booked on the delegator");

        (, uint256 debtAfter, , , , uint256 healthAfter) = IOrigPool(POOL).getUserAccountData(DELEGATOR);
        require(debtAfter > 0, "no debt after delegated borrow");
        require(healthAfter >= MIN_HEALTH, "health factor below 1.5 after delegated borrow");

        vm.prank(DELEGATEE);
        require(IOrigErc20(USDC).transfer(BALLET, USDC_AMOUNT), "forward to Ballet failed");
        require(IOrigErc20(USDC).balanceOf(BALLET) == balletBefore + USDC_AMOUNT, "Ballet did not receive USDC");

        vm.startPrank(DELEGATEE);
        require(IOrigErc20(USDC).approve(POOL, type(uint256).max), "USDC approve failed");
        IOrigPool(POOL).repay(USDC, type(uint256).max, 2, DELEGATOR);
        vm.stopPrank();

        (, uint256 debtAfterRepay, , , , ) = IOrigPool(POOL).getUserAccountData(DELEGATOR);
        require(debtAfterRepay == 0, "delegator debt remains after repayment");

        vm.prank(DELEGATOR);
        IOrigPool(POOL).withdraw(WETH, type(uint256).max, DELEGATOR);
        require(IOrigErc20(AWETH).balanceOf(DELEGATOR) == 0, "collateral remains after withdrawal");
    }

    function test_RouteB_BorrowWithoutDelegationReverts() public {
        _supplyWeth(DELEGATOR);
        vm.expectRevert();
        vm.prank(DELEGATEE);
        IOrigPool(POOL).borrow(USDC, USDC_AMOUNT, 2, 0, DELEGATOR);
    }

    function test_RouteA_BorrowWithoutCollateralReverts() public {
        vm.expectRevert();
        vm.prank(FUNDED_OWNER);
        IOrigPool(POOL).borrow(USDC, USDC_AMOUNT, 2, 0, FUNDED_OWNER);
    }
}
