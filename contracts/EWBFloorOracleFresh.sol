// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBFloorOracleFresh
/// @notice The floor oracle for the three fresh EWB rights (22 / 315 / 315 ETH).
///         It prices each tier separately, so the 22 ETH right and the 315 ETH
///         rights are each checked against their own valid floor and the vault's
///         ±5% deviation rule is never widened to fit a single 4.29 ETH floor.
///
/// @dev Read this before deploying:
///      - The live oracle at 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe has one
///        manual floor (4.29 ETH), no TWAP pool (ewbPool() == zero) and a
///        50 ETH MAX_MANUAL_FLOOR_NO_TWAP cap. One floor cannot be within 5% of
///        both 22 ETH and 315 ETH, and a 315 ETH floor could not even be set
///        under the 50 ETH cap. This fresh oracle keeps a floor per tier.
///      - The no-TWAP cap here is 500 ETH by default, so the EPIC tier floor
///        (315 ETH) can be set while no TWAP pool exists. The cap is an
///        owner-set bound only; the ±5% rule is kept in two places: at set time
///        against a configured TWAP source, and in the vault against each
///        right's face. No TWAP source is configured until one is deployed and
///        named; until then a manual floor is bounded only by this cap.
///      - Every floor read is either fresh and non-zero or it reverts
///        `Unavailable()`. A missing, stale or zero floor is never returned as
///        zero, so a deviation check cannot pass on an absent value.
///      - The live floors are set at `manualFloorSetAt` and live for
///        `manualFloorMaxAge` (7 days default). The ETH/USD price comes from a
///        Chainlink aggregator named in the constructor, checked for a
///        positive answer and `chainlinkMaxAge` freshness, scaled to 18
///        decimals. A stale or zero answer reverts `Unavailable()`.
///      - Not deployed and not audited. This source is a remediation contract,
///        not the verified 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529 vault's
///        oracle and not the live 0x5a82…1bEe oracle.
/// @notice The canonical Chainlink AggregatorV3 interface, as the ETH/USD feed's
///         own source declares it. `getRoundData` and `latestRoundData` return
///         the round id, answer, startedAt, updatedAt and answeredInRound.
interface IChainlinkAggregatorFresh {
    function decimals() external view returns (uint8);

    function description() external view returns (string memory);

    function version() external view returns (uint256);

    function getRoundData(uint80 roundId_)
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );

    function latestRoundData()
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );
}

interface IEWBTwapFloorSourceFresh {
    function getTWAPFloorETH() external view returns (uint256);
}

contract EWBFloorOracleFresh {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;

    uint8 public constant TIER_EPIC_ID = 0;
    uint8 public constant TIER_SUPER_RARE_ID = 1;
    uint8 public constant TIER_RARE_ID = 2;
    uint8 public constant TIER_STANDARD_ID = 3;
    uint8 public constant TIER_COUNT = 4;

    uint256 public constant MANUAL_FLOOR_MAX_DEVIATION_BPS = 500;

    struct TierFloor {
        uint256 floorETH;
        uint256 setAt;
    }

    address public immutable ethUsdFeed;
    uint8 private immutable _ethUsdDecimals;

    /// @notice Optional TWAP floor source. When zero, no TWAP exists and each
    ///         manual floor is bounded by `maxManualFloorNoTwap` only.
    address public twapSource;

    uint256 public manualFloorMaxAge = 604800;
    uint256 public maxManualFloorNoTwap = 500 ether;
    uint256 public chainlinkMaxAge = 3600;

    mapping(uint8 => TierFloor) private _tiers;

    event TierFloorSet(uint8 indexed tier, uint256 floorETH, uint256 setAt);
    event TwapSourceSet(address indexed source);
    event ManualFloorMaxAgeSet(uint256 maxAge);
    event MaxManualFloorNoTwapSet(uint256 cap);
    event ChainlinkMaxAgeSet(uint256 maxAge);

    error NotOwner();
    error InvalidTier(uint8 tier);
    error InvalidFloor();
    error Unavailable();
    error AboveNoTwapCap(uint256 floorETH, uint256 cap);
    error TwapUnavailable();
    error TwapDeviation(uint256 floorETH, uint256 twapFloorETH, uint256 maxDeviationBps);
    error FeedNotContract(address feed);

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    constructor(address ethUsdFeed_) {
        if (ethUsdFeed_ == address(0) || ethUsdFeed_.code.length == 0) {
            revert FeedNotContract(ethUsdFeed_);
        }
        uint8 feedDecimals = IChainlinkAggregatorFresh(ethUsdFeed_).decimals();
        if (feedDecimals > 18) revert FeedNotContract(ethUsdFeed_);
        ethUsdFeed = ethUsdFeed_;
        _ethUsdDecimals = feedDecimals;
    }

    // ── Owner configuration ──────────────────────────────────────────────

    /// @notice Set one tier's manual floor. With no TWAP source the floor must
    ///         be at or below `maxManualFloorNoTwap`. With a TWAP source the
    ///         floor must be within ±5% of the TWAP floor, and a TWAP read that
    ///         fails or returns zero refuses the floor.
    function setTierFloor(uint8 tier, uint256 floorETH) external onlyOwner {
        if (tier >= TIER_COUNT) revert InvalidTier(tier);
        if (floorETH == 0) revert InvalidFloor();

        address twap = twapSource;
        if (twap == address(0)) {
            if (floorETH > maxManualFloorNoTwap) {
                revert AboveNoTwapCap(floorETH, maxManualFloorNoTwap);
            }
        } else {
            uint256 twapFloor;
            try IEWBTwapFloorSourceFresh(twap).getTWAPFloorETH() returns (uint256 value) {
                twapFloor = value;
            } catch {
                revert TwapUnavailable();
            }
            if (twapFloor == 0) revert TwapUnavailable();
            uint256 diff = floorETH > twapFloor ? floorETH - twapFloor : twapFloor - floorETH;
            if (diff * 10000 > twapFloor * MANUAL_FLOOR_MAX_DEVIATION_BPS) {
                revert TwapDeviation(floorETH, twapFloor, MANUAL_FLOOR_MAX_DEVIATION_BPS);
            }
        }

        _tiers[tier] = TierFloor({floorETH: floorETH, setAt: block.timestamp});
        emit TierFloorSet(tier, floorETH, block.timestamp);
    }

    function setTwapSource(address source) external onlyOwner {
        twapSource = source;
        emit TwapSourceSet(source);
    }

    function setManualFloorMaxAge(uint256 maxAge) external onlyOwner {
        if (maxAge == 0) revert InvalidFloor();
        manualFloorMaxAge = maxAge;
        emit ManualFloorMaxAgeSet(maxAge);
    }

    function setMaxManualFloorNoTwap(uint256 cap) external onlyOwner {
        if (cap == 0) revert InvalidFloor();
        maxManualFloorNoTwap = cap;
        emit MaxManualFloorNoTwapSet(cap);
    }

    function setChainlinkMaxAge(uint256 maxAge) external onlyOwner {
        if (maxAge == 0) revert InvalidFloor();
        chainlinkMaxAge = maxAge;
        emit ChainlinkMaxAgeSet(maxAge);
    }

    // ── Reads ───────────────────────────────────────────────────────────

    /// @notice One tier's floor in ETH wei. Reverts `Unavailable()` when the
    ///         tier is unknown, unset, zero, dated in the future or older than
    ///         `manualFloorMaxAge`.
    function getTierFloorETH(uint8 tier) public view returns (uint256) {
        if (tier >= TIER_COUNT) revert InvalidTier(tier);
        TierFloor memory f = _tiers[tier];
        if (f.floorETH == 0 || f.setAt == 0) revert Unavailable();
        if (block.timestamp < f.setAt) revert Unavailable();
        if (block.timestamp - f.setAt > manualFloorMaxAge) revert Unavailable();
        return f.floorETH;
    }

    /// @notice The EPIC tier floor (tier 0, the 315 ETH deed right) under the
    ///         legacy single-floor getter name, so readers that ask for one
    ///         floor get the deed's tier floor instead of reverting.
    function getFloorPriceETH() external view returns (uint256) {
        return getTierFloorETH(TIER_EPIC_ID);
    }

    /// @notice One tier's floor in USD, at the ETH/USD price. Reverts
    ///         `Unavailable()` on any missing, stale or zero input.
    function getTierFloorUSD(uint8 tier) external view returns (uint256) {
        return (getTierFloorETH(tier) * getETHUSDPrice()) / 1e18;
    }

    /// @notice A read for the record: the floor as read, or `available = false`
    ///         with `floorETH = 0` when it would revert. `source` is this
    ///         oracle, and `readAt` is the block it was read in.
    function readTierFloor(uint8 tier)
        external
        view
        returns (
            uint256 floorETH,
            uint256 setAt,
            uint256 readAt,
            address source,
            bool available
        )
    {
        if (tier >= TIER_COUNT) revert InvalidTier(tier);
        TierFloor memory f = _tiers[tier];
        setAt = f.setAt;
        readAt = block.number;
        source = address(this);
        available = f.floorETH != 0 && f.setAt != 0 && block.timestamp >= f.setAt
            && block.timestamp - f.setAt <= manualFloorMaxAge;
        floorETH = available ? f.floorETH : 0;
    }

    /// @notice ETH/USD at 18 decimals from the Chainlink AggregatorV3 feed.
    ///         Reverts `Unavailable()` unless the round is complete and usable:
    ///         a non-zero round id, a positive answer, a non-zero startedAt and
    ///         updatedAt, `answeredInRound >= roundId` (the answer was carried
    ///         in this round, not a stale earlier one), `updatedAt` not in the
    ///         future and no older than `chainlinkMaxAge`.
    function getETHUSDPrice() public view returns (uint256) {
        (bool ok, bytes memory data) = ethUsdFeed.staticcall(
            abi.encodeWithSelector(IChainlinkAggregatorFresh.latestRoundData.selector)
        );
        if (!ok || data.length < 160) revert Unavailable();
        uint80 roundId;
        int256 answer;
        uint256 startedAt;
        uint256 updatedAt;
        uint80 answeredInRound;
        (roundId, answer, startedAt, updatedAt, answeredInRound) =
            abi.decode(data, (uint80, int256, uint256, uint256, uint80));
        if (roundId == 0) revert Unavailable();
        if (answer <= 0) revert Unavailable();
        if (startedAt == 0 || updatedAt == 0) revert Unavailable();
        if (answeredInRound < roundId) revert Unavailable();
        if (updatedAt > block.timestamp) revert Unavailable();
        if (block.timestamp - updatedAt > chainlinkMaxAge) revert Unavailable();
        uint256 scale = uint256(10) ** (uint256(18 - _ethUsdDecimals));
        uint256 scaled = uint256(answer) * scale;
        if (scaled == 0) revert Unavailable();
        return scaled;
    }
}
