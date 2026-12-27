// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface VmOracleFork {
    function skip(bool skipTest) external;
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
}

interface IChainlinkAggregator {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

interface IEWBGorillaOracleFork {
    function owner() external view returns (address);
    function ETH_USD_FEED() external view returns (address);
    function chainlinkMaxAge() external view returns (uint256);
    function manualFloorMaxAge() external view returns (uint256);
    function manualFloorSetAt() external view returns (uint256);
    function manualFloorETH() external view returns (uint256);
    function useManualFloor() external view returns (bool);
    function ewbPool() external view returns (address);
    function getFloorPriceETH() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
}

interface IAaveOracleFork {
    function getAssetPrice(address asset) external view returns (uint256);
}

interface IAavePoolConfigFork {
    function ADDRESSES_PROVIDER() external view returns (address);
    function getConfiguration(address asset) external view returns (uint256);
}

interface IAaveAddressesProviderFork {
    function getPriceOracle() external view returns (address);
}

/// Mainnet fork check of the oracle requirements EWBDeedCreditHandshake enforces:
/// EWBGorillaOracle wiring and fresh answers, the floor within the 315 ETH per-right
/// declared face, and Aave's own oracle and WETH reserve-threshold preconditions.
/// Read-only; skipped when no RPC is configured.
contract EWBDeedWrapperOracleRequirementsFork {
    VmOracleFork private constant vm = VmOracleFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address constant ORACLE = 0x5A82A37899219f58cBd21D7F1873554eb5A21bEe;
    address constant CHAINLINK_ETH_USD = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint256 constant PER_RIGHT_FACE_ETH = 315 ether;

    function setUp() public {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) { vm.skip(true); return; }
        uint256 blockNumber = vm.envOr("FORK_BLOCK_NUMBER", uint256(26706000));
        vm.createSelectFork(rpc, blockNumber);
        require(block.chainid == 1, "fork is not Ethereum Mainnet");
    }

    function testOracleWiring() public {
        require(ORACLE.code.length != 0, "no oracle code");
        IEWBGorillaOracleFork oracle = IEWBGorillaOracleFork(ORACLE);
        require(oracle.owner() == BALLET, "oracle owner is not Ballet");
        require(oracle.ETH_USD_FEED() == CHAINLINK_ETH_USD, "unexpected Chainlink feed");
        require(oracle.chainlinkMaxAge() != 0, "no Chainlink freshness window");
        require(oracle.manualFloorMaxAge() != 0, "no manual floor freshness window");
        require(oracle.manualFloorETH() != 0, "manual floor is zero");
        require(oracle.useManualFloor(), "manual floor is not the selected source");
        address pool = oracle.ewbPool();
        require(pool == address(0) || pool.code.length != 0, "pool pointer has no code");
    }

    function testOraclePriceRequirements() public {
        IEWBGorillaOracleFork oracle = IEWBGorillaOracleFork(ORACLE);
        // ETH/USD must answer positive; if it reverts, the Chainlink feed must be
        // genuinely older than the oracle's freshness window.
        try oracle.getETHUSDPrice() returns (uint256 ethUsd) {
            require(ethUsd > 0, "ETH/USD is zero");
        } catch {
            (, int256 answer,, uint256 updatedAt,) = IChainlinkAggregator(CHAINLINK_ETH_USD).latestRoundData();
            require(answer > 0, "Chainlink answer is not positive");
            require(updatedAt + oracle.chainlinkMaxAge() <= block.timestamp, "ETH/USD reverted while the feed is fresh");
        }
        // The floor must answer positive and not exceed the 315 ETH per-right face.
        // If it reverts, the manual floor must genuinely be stale; the wrapper then
        // reverts in _oracle() until the owner refreshes it with setManualFloor.
        try oracle.getFloorPriceETH() returns (uint256 floorEth) {
            require(floorEth > 0, "floor is zero");
            require(floorEth <= PER_RIGHT_FACE_ETH, "floor exceeds the declared per-right face");
        } catch {
            require(oracle.manualFloorSetAt() + oracle.manualFloorMaxAge() < block.timestamp,
                "floor reverted while the manual floor is fresh");
        }
    }

    function testAaveOracleAndReservePreconditions() public {
        address provider = IAavePoolConfigFork(POOL).ADDRESSES_PROVIDER();
        require(provider.code.length != 0, "no Aave addresses provider");
        address oracle = IAaveAddressesProviderFork(provider).getPriceOracle();
        require(oracle.code.length != 0, "no Aave oracle");
        require(IAaveOracleFork(oracle).getAssetPrice(USDC) > 0, "USDC oracle price is zero");
        require(IAaveOracleFork(oracle).getAssetPrice(WETH) > 0, "WETH oracle price is zero");
        uint256 config = IAavePoolConfigFork(POOL).getConfiguration(WETH);
        uint256 ltv = config & 0xffff;
        uint256 threshold = (config >> 16) & 0xffff;
        require(ltv > 0, "WETH LTV is zero");
        require(threshold > 0 && threshold <= 10_000, "WETH threshold outside the wrapper bound");
    }
}
