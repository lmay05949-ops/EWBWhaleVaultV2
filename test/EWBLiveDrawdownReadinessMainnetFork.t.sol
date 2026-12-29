// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface VmLiveReadiness {
    function skip(bool skipTest) external;
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function envOr(string calldata name, address defaultValue) external returns (address);
    function serializeAddress(string calldata objectKey, string calldata valueKey, address value)
        external
        returns (string memory);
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

struct LiveReserveConfiguration {
    uint256 data;
}

struct LiveReserveData {
    LiveReserveConfiguration configuration;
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

interface ILiveReadinessPool {
    function ADDRESSES_PROVIDER() external view returns (address);
    function getConfiguration(address asset) external view returns (LiveReserveConfiguration memory);
    function getReserveData(address asset) external view returns (LiveReserveData memory);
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

interface ILiveReadinessAddressProvider {
    function getPriceOracle() external view returns (address);
}

interface ILiveReadinessOracle {
    function getAssetPrice(address asset) external view returns (uint256);
}

interface ILiveReadinessToken {
    function balanceOf(address account) external view returns (uint256);
}

interface ILiveReadinessDebtToken {
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
}

interface ILiveReadinessDelegatee {
    function POOL() external view returns (address);
    function USDC() external view returns (address);
    function USDC_DEBT() external view returns (address);
    function owner() external view returns (address);
    function recipient() external view returns (address);
    function borrowCap() external view returns (uint256);
    function outstanding(address delegator) external view returns (uint256);
}

contract EWBLiveDrawdownReadinessMainnetFork {
    VmLiveReadiness private constant vm = VmLiveReadiness(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    struct ReadinessMetrics {
        address delegator;
        address delegatee;
        bool ready;
        bool delegateeConfigurationValid;
        string blocker;
        uint256 beneficiaryCollateral;
        uint256 beneficiaryDebt;
        uint256 beneficiaryAvailable;
        uint256 beneficiaryHealth;
        uint256 collateralBase;
        uint256 debtBase;
        uint256 availableBorrowsBase;
        uint256 liquidationThresholdBps;
        uint256 postBorrowHealthFactor;
        uint256 wethCollateral;
        uint256 wethLtvBps;
        uint256 wethLiquidationThresholdBps;
        uint256 delegationAllowance;
        uint256 borrowCap;
        uint256 outstanding;
        uint256 reserveLiquidity;
        uint256 wethPrice;
        uint256 usdcPrice;
        uint256 drawValueBase;
    }

    uint256 private constant FORK_BLOCK = 26_706_000;
    uint256 private constant DRAW_USDC = 20_000_000_000;
    uint256 private constant USDC_UNIT = 1_000_000;
    uint256 private constant TARGET_HEALTH_FACTOR = 2e18;

    address private constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant USDC_VARIABLE_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;

    address private aWeth;
    address private aUsdc;
    ILiveReadinessOracle private aaveOracle;

    function setUp() public {
        string memory rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) { vm.skip(true); return; }
        uint256 selectedBlock = vm.envOr("LIVE_READINESS_BLOCK", FORK_BLOCK);
        vm.createSelectFork(rpc, selectedBlock);
        require(block.chainid == 1, "readiness fork is not Ethereum Mainnet");
        require(block.number == selectedBlock, "readiness fork block mismatch");

        require(POOL.code.length != 0, "Aave Pool has no code");
        require(WETH.code.length != 0, "WETH has no code");
        require(USDC.code.length != 0, "USDC has no code");
        require(USDC_VARIABLE_DEBT.code.length != 0, "USDC debt token has no code");

        ILiveReadinessPool pool = ILiveReadinessPool(POOL);
        LiveReserveData memory wethReserve = pool.getReserveData(WETH);
        LiveReserveData memory usdcReserve = pool.getReserveData(USDC);
        require(
            usdcReserve.variableDebtTokenAddress == USDC_VARIABLE_DEBT,
            "configured USDC variable debt token does not match Aave"
        );
        require(wethReserve.aTokenAddress.code.length != 0, "WETH aToken has no code");
        require(usdcReserve.aTokenAddress.code.length != 0, "USDC aToken has no code");
        aWeth = wethReserve.aTokenAddress;
        aUsdc = usdcReserve.aTokenAddress;

        address provider = pool.ADDRESSES_PROVIDER();
        require(provider.code.length != 0, "Aave addresses provider has no code");
        address oracleAddress = ILiveReadinessAddressProvider(provider).getPriceOracle();
        require(oracleAddress.code.length != 0, "Aave oracle has no code");
        aaveOracle = ILiveReadinessOracle(oracleAddress);
        require(aaveOracle.getAssetPrice(WETH) != 0, "Aave WETH oracle price is zero");
        require(aaveOracle.getAssetPrice(USDC) != 0, "Aave USDC oracle price is zero");
    }

    function testReadOnlyLiveFundingReadiness() public {
        ReadinessMetrics memory m;
        m.delegator = vm.envOr("LIVE_DELEGATOR", address(0));
        m.delegatee = vm.envOr("LIVE_DELEGATEE", address(0));
        ILiveReadinessPool pool = ILiveReadinessPool(POOL);

        (m.beneficiaryCollateral, m.beneficiaryDebt, m.beneficiaryAvailable,,, m.beneficiaryHealth) =
            pool.getUserAccountData(BALLET);

        m.ready = true;
        m.wethPrice = aaveOracle.getAssetPrice(WETH);
        m.usdcPrice = aaveOracle.getAssetPrice(USDC);
        m.drawValueBase = _ceilDiv(DRAW_USDC * m.usdcPrice, USDC_UNIT);

        if (m.delegator == address(0)) {
            m.ready = false;
            m.blocker = _append(m.blocker, "LIVE_DELEGATOR is not configured");
        }
        if (m.delegatee == address(0)) {
            m.ready = false;
            m.blocker = _append(m.blocker, "LIVE_DELEGATEE is not configured");
        } else if (m.delegatee.code.length == 0) {
            m.ready = false;
            m.blocker = _append(m.blocker, "LIVE_DELEGATEE has no deployed code");
        }

        if (m.delegator != address(0) && m.delegatee.code.length != 0) {
            ILiveReadinessDelegatee candidate = ILiveReadinessDelegatee(m.delegatee);
            m.delegateeConfigurationValid = candidate.POOL() == POOL && candidate.USDC() == USDC
                && candidate.USDC_DEBT() == USDC_VARIABLE_DEBT && candidate.owner() == BALLET
                && candidate.recipient() == BALLET;
            if (!m.delegateeConfigurationValid) {
                m.ready = false;
                m.blocker = _append(m.blocker, "deployed delegatee configuration does not match route");
            }

            m.borrowCap = candidate.borrowCap();
            m.outstanding = candidate.outstanding(m.delegator);
            m.delegationAllowance =
                ILiveReadinessDebtToken(USDC_VARIABLE_DEBT).borrowAllowance(m.delegator, m.delegatee);
            m.wethCollateral = ILiveReadinessToken(aWeth).balanceOf(m.delegator);
            m.reserveLiquidity = ILiveReadinessToken(USDC).balanceOf(aUsdc);
            (m.collateralBase, m.debtBase, m.availableBorrowsBase, m.liquidationThresholdBps,,) =
                pool.getUserAccountData(m.delegator);
            if (m.debtBase + m.drawValueBase != 0) {
                m.postBorrowHealthFactor =
                    m.collateralBase * m.liquidationThresholdBps * 1e18 / (10_000 * (m.debtBase + m.drawValueBase));
            }

            if (m.wethCollateral == 0) {
                m.ready = false;
                m.blocker = _append(m.blocker, "delegator has no supplied WETH collateral");
            }
            if (m.availableBorrowsBase < m.drawValueBase) {
                m.ready = false;
                m.blocker = _append(m.blocker, "Aave borrowing capacity is below 20,000 USDC");
            }
            if (m.postBorrowHealthFactor < TARGET_HEALTH_FACTOR) {
                m.ready = false;
                m.blocker = _append(m.blocker, "post-borrow health factor would be below 2.0");
            }
            if (m.delegationAllowance < DRAW_USDC) {
                m.ready = false;
                m.blocker = _append(m.blocker, "Aave credit delegation is below 20,000 USDC");
            }
            if (m.borrowCap < m.outstanding || m.borrowCap - m.outstanding < DRAW_USDC) {
                m.ready = false;
                m.blocker = _append(m.blocker, "delegatee cap has less than 20,000 USDC remaining");
            }
            if (m.reserveLiquidity < DRAW_USDC) {
                m.ready = false;
                m.blocker = _append(m.blocker, "Aave USDC reserve has insufficient liquidity");
            }
        }

        uint256 usdcConfiguration = pool.getConfiguration(USDC).data;
        if (!_bit(usdcConfiguration, 56) || _bit(usdcConfiguration, 57) || !_bit(usdcConfiguration, 58) || _bit(usdcConfiguration, 60)) {
            m.ready = false;
            m.blocker = _append(m.blocker, "Aave USDC reserve is inactive, frozen, or borrowing-disabled");
        }
        uint256 wethConfiguration = pool.getConfiguration(WETH).data;
        m.wethLtvBps = wethConfiguration & 0xffff;
        m.wethLiquidationThresholdBps = (wethConfiguration >> 16) & 0xffff;
        if (
            !_bit(wethConfiguration, 56) || _bit(wethConfiguration, 57) || _bit(wethConfiguration, 60) || m.wethLtvBps == 0
                || m.wethLiquidationThresholdBps == 0
        ) {
            m.ready = false;
            m.blocker = _append(m.blocker, "Aave WETH reserve is not eligible as collateral");
        }
        if (m.ready) {
            m.blocker = "All configured live funding prerequisites passed; no transaction prepared.";
        }
        if (bytes(m.blocker).length == 0) m.blocker = "Live readiness could not be verified.";

        _writeResult(m);
    }

    function _writeResult(ReadinessMetrics memory m) private {
        string memory key = "liveReadiness";
        key = vm.serializeBool(key, "readOnlyFork", true);
        key = vm.serializeBool(key, "realFundingVerified", m.ready);
        key = vm.serializeBool(key, "financialHold", true);
        key = vm.serializeString(key, "readinessStatus", m.ready ? "READY" : "BLOCKED");
        key = vm.serializeString(key, "blocker", m.blocker);
        key = vm.serializeString(key, "testStatus", "PASS");
        key = vm.serializeUint(key, "forkBlockNumber", block.number);
        key = vm.serializeUint(key, "chainId", block.chainid);
        key = vm.serializeAddress(key, "beneficiary", BALLET);
        key = vm.serializeAddress(key, "liveDelegator", m.delegator);
        key = vm.serializeAddress(key, "liveDelegatee", m.delegatee);
        key = vm.serializeBool(key, "delegateeConfigurationValid", m.delegateeConfigurationValid);
        key = vm.serializeUint(key, "beneficiaryCollateralBase", m.beneficiaryCollateral);
        key = vm.serializeUint(key, "beneficiaryDebtBase", m.beneficiaryDebt);
        key = vm.serializeUint(key, "beneficiaryAvailableBorrowsBase", m.beneficiaryAvailable);
        key = vm.serializeUint(key, "beneficiaryHealthFactor", m.beneficiaryHealth);
        key = vm.serializeUint(key, "delegatorCollateralBase", m.collateralBase);
        key = vm.serializeUint(key, "delegatorDebtBase", m.debtBase);
        key = vm.serializeUint(key, "delegatorAvailableBorrowsBase", m.availableBorrowsBase);
        key = vm.serializeUint(key, "delegatorLiquidationThresholdBps", m.liquidationThresholdBps);
        key = vm.serializeUint(key, "postBorrowHealthFactor", m.postBorrowHealthFactor);
        key = vm.serializeUint(key, "suppliedWethCollateralWei", m.wethCollateral);
        key = vm.serializeUint(key, "wethReserveLtvBps", m.wethLtvBps);
        key = vm.serializeUint(key, "wethReserveLiquidationThresholdBps", m.wethLiquidationThresholdBps);
        key = vm.serializeUint(key, "delegationAllowance", m.delegationAllowance);
        key = vm.serializeUint(key, "delegateeBorrowCap", m.borrowCap);
        key = vm.serializeUint(key, "delegateeOutstandingPrincipal", m.outstanding);
        key = vm.serializeUint(key, "aaveUsdcReserveLiquidity", m.reserveLiquidity);
        key = vm.serializeUint(key, "wethOraclePrice", m.wethPrice);
        key = vm.serializeUint(key, "usdcOraclePrice", m.usdcPrice);
        key = vm.serializeUint(key, "drawValueBase", m.drawValueBase);
        key = vm.serializeString(key, "transactionPrepared", "false");
        vm.writeJson(key, "live-readiness-result.json");
    }

    function _append(string memory current, string memory next) private pure returns (string memory) {
        if (bytes(current).length == 0) return next;
        return string.concat(current, "; ", next);
    }

    function _bit(uint256 value, uint256 bitIndex) private pure returns (bool) {
        return ((value >> bitIndex) & 1) == 1;
    }

    function _ceilDiv(uint256 numerator, uint256 denominator) private pure returns (uint256) {
        require(denominator != 0, "division by zero");
        return numerator == 0 ? 0 : (numerator - 1) / denominator + 1;
    }
}
