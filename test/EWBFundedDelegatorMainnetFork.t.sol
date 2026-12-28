// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBAtomicDrawdownDelegatee.sol";

interface VmFundedFork {
    function skip(bool skipTest) external;
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function deal(address account, uint256 newBalance) external;
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function expectRevert(bytes4 selector) external;
    function expectPartialRevert(bytes4 selector) external;
    function readFileBinary(string calldata path) external view returns (bytes memory);
    function serializeBool(string calldata objectKey, string calldata valueKey, bool value)
        external
        returns (string memory);
    function serializeString(string calldata objectKey, string calldata valueKey, string calldata value)
        external
        returns (string memory);
    function serializeAddress(string calldata objectKey, string calldata valueKey, address value)
        external
        returns (string memory);
    function serializeUint(string calldata objectKey, string calldata valueKey, uint256 value)
        external
        returns (string memory);
    function writeJson(string calldata json, string calldata path) external;
}

struct AaveReserveConfiguration {
    uint256 data;
}

struct AaveReserveData {
    AaveReserveConfiguration configuration;
    uint128 liquidityIndex;
    uint128 currentLiquidityRate;
    uint128 variableBorrowIndex;
    uint128 currentVariableBorrowRate;
    uint128 currentStableBorrowRate;
    uint40 lastUpdateTimestamp;
    uint16 id;
    address aTokenAddress;
    address stableDebtTokenAddress;
    address variableDebtTokenAddress;
    address interestRateStrategyAddress;
    uint128 accruedToTreasury;
    uint128 unbacked;
    uint128 isolationModeTotalDebt;
}

interface IFundedForkPool {
    function ADDRESSES_PROVIDER() external view returns (address);
    function getConfiguration(address asset) external view returns (AaveReserveConfiguration memory);
    function getReserveData(address asset) external view returns (AaveReserveData memory);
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
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf)
        external;
    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf)
        external
        returns (uint256);
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);
}

interface IFundedForkAddressProvider {
    function getPriceOracle() external view returns (address);
}

interface IFundedForkOracle {
    function getAssetPrice(address asset) external view returns (uint256);
}

interface IFundedForkWeth {
    function deposit() external payable;
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IFundedForkErc20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address recipient, uint256 amount) external returns (bool);
}

interface IFundedForkAToken {
    function balanceOf(address account) external view returns (uint256);
}

interface IFundedForkDebtToken {
    function approveDelegation(address delegatee, uint256 amount) external;
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}

contract EWBFundedDelegatorMainnetFork {
    VmFundedFork private constant vm = VmFundedFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    struct LifecycleMetrics {
        address delegatee;
        uint256 minimumWeth;
        uint256 suppliedWeth;
        uint256 collateralBefore;
        uint256 availableBefore;
        uint256 debtAfterBorrow;
        uint256 healthAfterBorrow;
        uint256 debtAfterAccrual;
        uint256 finalRepaymentFunding;
        uint256 supplyGas;
        uint256 delegationGas;
        uint256 borrowGas;
        uint256 partialRepayGas;
        uint256 finalRepayGas;
        uint256 withdrawGas;
        uint256 withdrawnWeth;
    }

    uint256 private constant FORK_BLOCK = 26_706_000;
    uint256 private constant DRAW_USDC = 10_000_000_000;
    uint256 private constant CAP_USDC = 20_000_000_000;
    uint256 private constant USDC_UNIT = 1_000_000;
    uint256 private constant TARGET_HEALTH_FACTOR = 2e18;
    uint256 private constant HEALTH_FACTOR_BUFFER_BPS = 100;
    uint256 private constant WETH_ROUNDING_BUFFER = 0.01 ether;

    address private constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant USDC_VARIABLE_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address private constant DELEGATOR = address(0xE0B0B0);
    bytes32 private constant ORIGINAL_PAYLOAD_SHA256 =
        0x6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df;

    IFundedForkOracle private aaveOracle;
    address private aWeth;
    address private aUsdc;
    uint256 private wethPrice;
    uint256 private usdcPrice;
    uint256 private wethLiquidationThresholdBps;
    uint256 private wethLtvBps;
    uint256 private wethDecimals;
    uint256 private usdcDecimals;

    function setUp() public {
        string memory rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) { vm.skip(true); return; }
        vm.createSelectFork(rpc, FORK_BLOCK);
        require(block.chainid == 1, "fork is not Ethereum Mainnet");
        require(block.number == FORK_BLOCK, "fork block mismatch");

        _verifyAaveReserves();
        _verifyOriginalPayload();
        require(DELEGATOR.code.length == 0, "test delegator address is not isolated");
        (uint256 existingCollateral, uint256 existingDebt,,,,) = IFundedForkPool(POOL).getUserAccountData(DELEGATOR);
        require(existingCollateral == 0 && existingDebt == 0, "test delegator has an existing Aave position");
    }

    function testFundingBorrowForwardAccruedRepaymentAndCollateralWithdrawal() public {
        LifecycleMetrics memory metrics;
        metrics.minimumWeth = _requiredWeth(DRAW_USDC, TARGET_HEALTH_FACTOR);
        metrics.suppliedWeth =
            _ceilDiv(metrics.minimumWeth * (10_000 + HEALTH_FACTOR_BUFFER_BPS), 10_000) + WETH_ROUNDING_BUFFER;

        uint256 gasStart = gasleft();
        _fundAndSupply(DELEGATOR, metrics.suppliedWeth);
        metrics.supplyGas = gasStart - gasleft();

        (metrics.collateralBefore,, metrics.availableBefore,,,) = IFundedForkPool(POOL).getUserAccountData(DELEGATOR);
        require(metrics.collateralBefore > 0, "funded WETH collateral missing");
        require(
            metrics.availableBefore >= _ceilDiv(DRAW_USDC * usdcPrice, USDC_UNIT), "Aave borrowing capacity below draw"
        );

        metrics.delegatee = address(new EWBAtomicDrawdownDelegatee(BALLET, BALLET));
        EWBAtomicDrawdownDelegatee delegatee = EWBAtomicDrawdownDelegatee(metrics.delegatee);
        require(delegatee.POOL() == POOL, "delegatee Pool mismatch");
        require(delegatee.USDC() == USDC, "delegatee USDC mismatch");
        require(delegatee.USDC_DEBT() == USDC_VARIABLE_DEBT, "delegatee debt-token mismatch");
        require(delegatee.owner() == BALLET, "delegatee owner mismatch");
        require(delegatee.recipient() == BALLET, "delegatee recipient mismatch");
        require(delegatee.borrowCap() == CAP_USDC, "delegatee cap mismatch");

        gasStart = gasleft();
        vm.prank(DELEGATOR);
        IFundedForkDebtToken(USDC_VARIABLE_DEBT).approveDelegation(metrics.delegatee, DRAW_USDC);
        metrics.delegationGas = gasStart - gasleft();
        require(
            IFundedForkDebtToken(USDC_VARIABLE_DEBT).borrowAllowance(DELEGATOR, metrics.delegatee) == DRAW_USDC,
            "exact delegation allowance not recorded"
        );

        uint256 beneficiaryBefore = IFundedForkErc20(USDC).balanceOf(BALLET);
        gasStart = gasleft();
        vm.prank(BALLET);
        delegatee.borrowAndForward(DELEGATOR, DRAW_USDC);
        metrics.borrowGas = gasStart - gasleft();

        require(
            IFundedForkErc20(USDC).balanceOf(BALLET) - beneficiaryBefore == DRAW_USDC,
            "settlement not exactly 10,000 USDC"
        );
        require(IFundedForkErc20(USDC).balanceOf(address(delegatee)) == 0, "delegatee retained unexpected USDC");
        metrics.debtAfterBorrow = IFundedForkDebtToken(USDC_VARIABLE_DEBT).balanceOf(DELEGATOR);
        require(metrics.debtAfterBorrow >= DRAW_USDC, "USDC variable debt not booked on delegator");
        require(metrics.debtAfterBorrow <= DRAW_USDC + 100, "unexpected debt amount");
        require(
            IFundedForkDebtToken(USDC_VARIABLE_DEBT).borrowAllowance(DELEGATOR, metrics.delegatee) == 0,
            "exact delegation was not consumed"
        );
        require(delegatee.outstanding(DELEGATOR) == DRAW_USDC, "principal tracking mismatch");
        (,,,,, metrics.healthAfterBorrow) = IFundedForkPool(POOL).getUserAccountData(DELEGATOR);
        require(metrics.healthAfterBorrow >= TARGET_HEALTH_FACTOR, "post-borrow HF below 2.0");

        vm.warp(block.timestamp + 30 days);
        metrics.debtAfterAccrual = IFundedForkDebtToken(USDC_VARIABLE_DEBT).balanceOf(DELEGATOR);
        require(metrics.debtAfterAccrual >= DRAW_USDC, "accrued debt read is below principal");
        _fundRepaymentFromReserveAToken(aUsdc, address(delegatee), USDC_UNIT);

        gasStart = gasleft();
        vm.prank(BALLET);
        delegatee.repayFor(DELEGATOR, USDC_UNIT);
        metrics.partialRepayGas = gasStart - gasleft();
        require(delegatee.outstanding(DELEGATOR) == DRAW_USDC - USDC_UNIT, "partial principal accounting mismatch");

        metrics.finalRepaymentFunding = _fundRepaymentFromReserveAToken(
            aUsdc, metrics.delegatee, IFundedForkDebtToken(USDC_VARIABLE_DEBT).balanceOf(DELEGATOR)
        );
        gasStart = gasleft();
        vm.prank(BALLET);
        delegatee.repayFor(DELEGATOR, type(uint256).max);
        metrics.finalRepayGas = gasStart - gasleft();
        require(
            IFundedForkDebtToken(USDC_VARIABLE_DEBT).balanceOf(DELEGATOR) == 0, "accrued variable debt not fully repaid"
        );
        require(delegatee.outstanding(DELEGATOR) == 0, "principal accounting not cleared");
        require(delegatee.totalOutstanding() == 0, "aggregate outstanding not cleared");

        uint256 wethBeforeWithdraw = IFundedForkWeth(WETH).balanceOf(DELEGATOR);
        gasStart = gasleft();
        vm.prank(DELEGATOR);
        metrics.withdrawnWeth = IFundedForkPool(POOL).withdraw(WETH, type(uint256).max, DELEGATOR);
        metrics.withdrawGas = gasStart - gasleft();
        // Aave's liquidity index accrues and rounds per second, so a full withdrawal
        // can differ from the supplied amount by rounding dust (a few wei).
        uint256 dust = 1e6;
        require(
            metrics.withdrawnWeth + dust >= metrics.suppliedWeth && metrics.withdrawnWeth <= metrics.suppliedWeth + dust,
            "unexpected WETH withdrawal amount"
        );
        require(
            IFundedForkWeth(WETH).balanceOf(DELEGATOR) - wethBeforeWithdraw == metrics.withdrawnWeth,
            "collateral not returned to delegator"
        );
        require(IFundedForkAToken(aWeth).balanceOf(DELEGATOR) == 0, "aWETH collateral remains");

        _writeEvidence(metrics);
    }

    function testRejectsUnauthorizedCaller() public {
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.expectRevert(EWBAtomicDrawdownDelegatee.NotOwner.selector);
        vm.prank(address(0xBAD));
        delegatee.borrowAndForward(DELEGATOR, 1);
    }

    function testRejectsNoCollateral() public {
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.prank(DELEGATOR);
        IFundedForkDebtToken(USDC_VARIABLE_DEBT).approveDelegation(address(delegatee), DRAW_USDC);
        vm.expectRevert(EWBAtomicDrawdownDelegatee.NoCollateral.selector);
        vm.prank(BALLET);
        delegatee.borrowAndForward(DELEGATOR, DRAW_USDC);
    }

    function testRejectsInsufficientCollateral() public {
        _fundAndSupply(DELEGATOR, 0.01 ether);
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.prank(DELEGATOR);
        IFundedForkDebtToken(USDC_VARIABLE_DEBT).approveDelegation(address(delegatee), DRAW_USDC);
        vm.prank(BALLET);
        (bool success,) = address(delegatee).call(abi.encodeCall(delegatee.borrowAndForward, (DELEGATOR, DRAW_USDC)));
        require(!success, "under-collateralized borrow unexpectedly succeeded");
        require(IFundedForkDebtToken(USDC_VARIABLE_DEBT).balanceOf(DELEGATOR) == 0, "debt recorded for failed borrow");
    }

    function testRejectsInsufficientDelegation() public {
        uint256 wethAmount = _requiredWeth(DRAW_USDC, TARGET_HEALTH_FACTOR) + 1 ether;
        _fundAndSupply(DELEGATOR, wethAmount);
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.expectPartialRevert(EWBAtomicDrawdownDelegatee.DelegationMissing.selector);
        vm.prank(BALLET);
        delegatee.borrowAndForward(DELEGATOR, DRAW_USDC);
    }

    function testRejectsBorrowAboveCap() public {
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.expectPartialRevert(EWBAtomicDrawdownDelegatee.BorrowCapExceeded.selector);
        vm.prank(BALLET);
        delegatee.borrowAndForward(DELEGATOR, CAP_USDC + 1);
    }

    function testRejectsPostBorrowHealthBelowContractFloor() public {
        uint256 amount = _requiredWeth(DRAW_USDC, 1.4e18) + 0.001 ether;
        _fundAndSupply(DELEGATOR, amount);
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.prank(DELEGATOR);
        IFundedForkDebtToken(USDC_VARIABLE_DEBT).approveDelegation(address(delegatee), DRAW_USDC);
        vm.expectPartialRevert(EWBAtomicDrawdownDelegatee.HealthFactorTooLow.selector);
        vm.prank(BALLET);
        delegatee.borrowAndForward(DELEGATOR, DRAW_USDC);
        require(
            IFundedForkDebtToken(USDC_VARIABLE_DEBT).balanceOf(DELEGATOR) == 0,
            "unsafe debt persisted after reverted borrow"
        );
    }

    function testReportsExistingOnePointFiveHealthFloorMismatch() public {
        uint256 amount = _requiredWeth(DRAW_USDC, 1.75e18) + 0.001 ether;
        _fundAndSupply(DELEGATOR, amount);
        EWBAtomicDrawdownDelegatee delegatee = new EWBAtomicDrawdownDelegatee(BALLET, BALLET);
        vm.prank(DELEGATOR);
        IFundedForkDebtToken(USDC_VARIABLE_DEBT).approveDelegation(address(delegatee), DRAW_USDC);
        vm.prank(BALLET);
        delegatee.borrowAndForward(DELEGATOR, DRAW_USDC);
        (,,,,, uint256 healthAfterBorrow) = IFundedForkPool(POOL).getUserAccountData(DELEGATOR);
        require(healthAfterBorrow > 1.5e18, "contract health floor not met");
        require(healthAfterBorrow < TARGET_HEALTH_FACTOR, "test position did not expose 2.0 policy gap");
    }

    function testRejectsInvalidSettlementConfiguration() public {
        vm.expectRevert(EWBAtomicDrawdownDelegatee.ZeroAddress.selector);
        new EWBAtomicDrawdownDelegatee(address(0), BALLET);
        vm.expectRevert(EWBAtomicDrawdownDelegatee.ZeroAddress.selector);
        new EWBAtomicDrawdownDelegatee(BALLET, address(0));
    }

    function _verifyAaveReserves() private {
        require(POOL.code.length != 0, "Aave Pool has no code");
        require(WETH.code.length != 0, "WETH has no code");
        require(USDC.code.length != 0, "USDC has no code");
        require(USDC_VARIABLE_DEBT.code.length != 0, "USDC debt token has no code");

        IFundedForkPool pool = IFundedForkPool(POOL);
        AaveReserveData memory wethReserve = pool.getReserveData(WETH);
        AaveReserveData memory usdcReserve = pool.getReserveData(USDC);
        require(wethReserve.variableDebtTokenAddress != address(0), "WETH reserve is not initialized");
        require(
            usdcReserve.variableDebtTokenAddress == USDC_VARIABLE_DEBT,
            "configured USDC variable debt token does not match Aave reserve"
        );
        require(usdcReserve.aTokenAddress.code.length != 0, "USDC aToken has no code");
        require(wethReserve.aTokenAddress.code.length != 0, "WETH aToken has no code");

        uint256 wethConfiguration = pool.getConfiguration(WETH).data;
        uint256 usdcConfiguration = pool.getConfiguration(USDC).data;
        wethLtvBps = wethConfiguration & 0xffff;
        wethLiquidationThresholdBps = (wethConfiguration >> 16) & 0xffff;
        wethDecimals = (wethConfiguration >> 48) & 0xff;
        usdcDecimals = (usdcConfiguration >> 48) & 0xff;
        require(wethDecimals == 18, "Aave WETH decimals mismatch");
        require(usdcDecimals == 6, "Aave USDC decimals mismatch");
        require(wethLtvBps > 0, "WETH is not enabled as collateral");
        require(wethLiquidationThresholdBps > 0, "WETH liquidation threshold is zero");
        require(_bit(wethConfiguration, 56), "WETH reserve is inactive");
        require(!_bit(wethConfiguration, 57), "WETH reserve is frozen");
        require(_bit(usdcConfiguration, 56), "USDC reserve is inactive");
        require(!_bit(usdcConfiguration, 57), "USDC reserve is frozen");
        require(_bit(usdcConfiguration, 58), "USDC borrowing is disabled");

        aWeth = wethReserve.aTokenAddress;
        aUsdc = usdcReserve.aTokenAddress;
        address provider = pool.ADDRESSES_PROVIDER();
        require(provider.code.length != 0, "Aave addresses provider has no code");
        address oracleAddress = IFundedForkAddressProvider(provider).getPriceOracle();
        require(oracleAddress.code.length != 0, "Aave oracle has no code");
        aaveOracle = IFundedForkOracle(oracleAddress);
        wethPrice = aaveOracle.getAssetPrice(WETH);
        usdcPrice = aaveOracle.getAssetPrice(USDC);
        require(wethPrice != 0 && usdcPrice != 0, "Aave oracle returned zero asset price");
    }

    function _verifyOriginalPayload() private view {
        bytes memory payload = vm.readFileBinary("unsigned-review.json");
        require(sha256(payload) == ORIGINAL_PAYLOAD_SHA256, "pinned original payload hash changed");
    }

    function _fundAndSupply(address delegator, uint256 wethAmount) private {
        vm.deal(delegator, wethAmount + 1 ether);
        vm.prank(delegator);
        IFundedForkWeth(WETH).deposit{value: wethAmount}();
        vm.prank(delegator);
        require(IFundedForkWeth(WETH).approve(POOL, wethAmount), "WETH approval failed");
        vm.prank(delegator);
        IFundedForkPool(POOL).supply(WETH, wethAmount, delegator, 0);
        // Aave's liquidity index rounds the minted aTokens down by up to 1 wei.
        uint256 supplied = IFundedForkAToken(aWeth).balanceOf(delegator);
        require(supplied <= wethAmount && wethAmount - supplied <= 1, "Aave WETH supply mismatch");
    }

    function _fundRepaymentFromReserveAToken(address aToken, address recipient, uint256 amount)
        private
        returns (uint256)
    {
        uint256 reserveLiquidity = IFundedForkErc20(USDC).balanceOf(aToken);
        require(reserveLiquidity >= amount, "Aave USDC reserve liquidity below repayment");
        vm.prank(aToken);
        require(IFundedForkErc20(USDC).transfer(recipient, amount), "fork-only reserve repayment transfer failed");
        return amount;
    }

    function _requiredWeth(uint256 debtUsdc, uint256 targetHealthFactor) private view returns (uint256) {
        uint256 debtBase = _ceilDiv(debtUsdc * usdcPrice, 10 ** usdcDecimals);
        uint256 numerator = debtBase * targetHealthFactor * 10_000 * 1e18;
        uint256 denominator = wethPrice * wethLiquidationThresholdBps * 1e18;
        return _ceilDiv(numerator, denominator);
    }

    function _writeEvidence(LifecycleMetrics memory metrics) private {
        string memory key = "fundedFork";
        key = vm.serializeBool(key, "simulationOnly", true);
        key = vm.serializeBool(key, "realFundingVerified", false);
        key = vm.serializeBool(key, "financialHold", true);
        key = vm.serializeString(key, "testStatus", "PASS");
        key = vm.serializeString(key, "gitCommit", vm.envOr("GITHUB_SHA", string("local")));
        key = vm.serializeString(key, "githubActionsRunId", vm.envOr("GITHUB_RUN_ID", string("local")));
        key = vm.serializeUint(key, "forkBlockNumber", block.number);
        key = vm.serializeUint(key, "chainId", block.chainid);
        key = vm.serializeString(key, "solcVersion", "0.8.26");
        key = vm.serializeString(
            key, "originalPayloadSha256", "6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df"
        );
        key = vm.serializeAddress(key, "pool", POOL);
        key = vm.serializeAddress(key, "weth", WETH);
        key = vm.serializeAddress(key, "usdc", USDC);
        key = vm.serializeAddress(key, "usdcVariableDebtToken", USDC_VARIABLE_DEBT);
        key = vm.serializeAddress(key, "aaveOracle", address(aaveOracle));
        key = vm.serializeAddress(key, "wethAToken", aWeth);
        key = vm.serializeAddress(key, "usdcAToken", aUsdc);
        key = vm.serializeAddress(key, "simulatedDelegator", DELEGATOR);
        key = vm.serializeAddress(key, "forkOnlyDelegatee", metrics.delegatee);
        key = vm.serializeAddress(key, "debtHolder", DELEGATOR);
        key = vm.serializeAddress(key, "beneficiary", BALLET);
        key = vm.serializeUint(key, "wethOraclePrice", wethPrice);
        key = vm.serializeUint(key, "usdcOraclePrice", usdcPrice);
        key = vm.serializeUint(key, "wethReserveLtvBps", wethLtvBps);
        key = vm.serializeUint(key, "wethLiquidationThresholdBps", wethLiquidationThresholdBps);
        key = vm.serializeUint(key, "wethDecimals", wethDecimals);
        key = vm.serializeUint(key, "usdcDecimals", usdcDecimals);
        key = vm.serializeUint(key, "drawdownUsdcBaseUnits", DRAW_USDC);
        key = vm.serializeUint(key, "requiredWethWeiAtHealthFactor2", metrics.minimumWeth);
        key = vm.serializeUint(key, "suppliedWethWei", metrics.suppliedWeth);
        key = vm.serializeUint(key, "collateralBaseBeforeBorrow", metrics.collateralBefore);
        key = vm.serializeUint(key, "availableBorrowsBaseBeforeBorrow", metrics.availableBefore);
        key = vm.serializeUint(key, "delegationAllowance", DRAW_USDC);
        key = vm.serializeUint(key, "usdcBorrowed", DRAW_USDC);
        key = vm.serializeUint(key, "usdcDeliveredToBeneficiary", DRAW_USDC);
        key = vm.serializeUint(key, "postBorrowHealthFactor", metrics.healthAfterBorrow);
        key = vm.serializeUint(key, "debtAfterThirtyDayAccrual", metrics.debtAfterAccrual);
        key = vm.serializeString(
            key, "repaymentFundingSource", "Fork-only impersonation of Aave USDC reserve aToken; not real funding"
        );
        key = vm.serializeUint(key, "finalRepaymentFundingUsdc", metrics.finalRepaymentFunding);
        key = vm.serializeBool(key, "variableDebtCleared", true);
        key = vm.serializeBool(key, "principalAccountingCleared", true);
        key = vm.serializeBool(key, "collateralWithdrawn", true);
        key = vm.serializeUint(key, "wethWithdrawnWei", metrics.withdrawnWeth);
        key = vm.serializeUint(key, "gasSupplyMeasured", metrics.supplyGas);
        key = vm.serializeUint(key, "gasDelegationMeasured", metrics.delegationGas);
        key = vm.serializeUint(key, "gasBorrowAndForwardMeasured", metrics.borrowGas);
        key = vm.serializeUint(key, "gasPartialRepayMeasured", metrics.partialRepayGas);
        key = vm.serializeUint(key, "gasFinalRepayMeasured", metrics.finalRepayGas);
        key = vm.serializeUint(key, "gasCollateralWithdrawMeasured", metrics.withdrawGas);
        vm.writeJson(key, "funded-fork-result.json");
    }

    function _bit(uint256 value, uint256 bitIndex) private pure returns (bool) {
        return ((value >> bitIndex) & 1) == 1;
    }

    function _ceilDiv(uint256 numerator, uint256 denominator) private pure returns (uint256) {
        require(denominator != 0, "division by zero");
        return numerator == 0 ? 0 : (numerator - 1) / denominator + 1;
    }
}
