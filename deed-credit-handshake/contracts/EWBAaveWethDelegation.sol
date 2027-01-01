// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @dev Minimal interfaces for the Aave V3 WETH credit-delegation handshake.
interface IWeth9 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
}
interface IWethDebtToken {
    function borrowAllowance(address from, address to) external view returns (uint256);
}
interface IAaveWethPool {
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf) external;
    function getUserAccountData(address user)
        external
        view
        returns (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, uint256 ltv, uint256 hf);
    function ADDRESSES_PROVIDER() external view returns (address);
}
interface IAaveAddressesProvider {
    function getPriceOracle() external view returns (address);
}
interface IAavePriceOracle {
    function getAssetPrice(address asset) external view returns (uint256);
}
interface ILockVault {
    function getLock(uint256 lockId)
        external
        view
        returns (uint256[] memory tokenIds, uint256 faceETH, uint256 faceUSD, uint256 lockedAt, uint256 expiresAt, bool active, string memory purpose);
}
interface IRightToken {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @title EWBAaveWethDelegation
/// @notice Separate Aave V3 WETH credit-delegation handshake for WhaleVault V2
///         lock ID 2 (tokens #636 and #640, recorded 630 ETH face). It does
///         not touch the 10,000 USDC route in EWBRouteOneFundingWrapper.
///         The creditor supplies WETH collateral to Aave and delegates WETH
///         borrowing to this contract; Ballet draws and the borrowed WETH is
///         forwarded only to Ballet. No fixed facility cap: each draw is bounded
///         by the live delegation allowance, reserve liquidity, borrowing
///         capacity and the 1.5 health-factor floor before and after.
contract EWBAaveWethDelegation {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant LOCK_ID = 2;
    uint256 public constant RIGHT_A = 636;
    uint256 public constant RIGHT_B = 640;
    uint256 public constant FACE = 630 ether;
    uint256 public constant MIN_HF = 1.5e18;

    address public immutable weth;
    address public immutable pool;
    address public immutable debtToken;
    address public immutable aWeth;
    address public immutable aaveOracle;
    address public immutable whale;
    address public immutable nft;
    address public immutable creditor;

    bytes32 public deedHash;
    bool public accepted;
    uint256 public cumulativeDrawn;
    bool private entered;

    event DeedAccepted(address indexed creditor, bytes32 indexed deedHash, uint256 lockId, uint256 faceETH);
    event WethForwarded(address indexed creditor, address indexed beneficiary, uint256 amount, uint256 hfBefore, uint256 hfAfter);

    error Unauthorized();
    error Configuration();
    error InvalidState();
    error InvalidSecurity();
    error DelegationMissing();
    error InsufficientLiquidity();
    error InsufficientCapacity();
    error HealthFactorTooLow();
    error Settlement();
    error Reentrant();

    constructor(
        address weth_,
        address pool_,
        address debtToken_,
        address aWeth_,
        address aaveOracle_,
        address whale_,
        address nft_,
        address creditor_
    ) {
        if (
            weth_ == address(0) || pool_ == address(0) || debtToken_ == address(0) || aWeth_ == address(0)
                || aaveOracle_ == address(0) || whale_ == address(0) || nft_ == address(0)
                || creditor_ == address(0) || creditor_ == BALLET
        ) revert Configuration();
        weth = weth_;
        pool = pool_;
        debtToken = debtToken_;
        aWeth = aWeth_;
        aaveOracle = aaveOracle_;
        whale = whale_;
        nft = nft_;
        creditor = creditor_;
    }

    /// @notice The creditor accepts the deed on chain after the deed hashes
    ///         were agreed off chain. Only the creditor can accept.
    function acceptDeed(bytes32 deedHash_) external {
        if (msg.sender != creditor) revert Unauthorized();
        if (deedHash_ == bytes32(0) || accepted) revert InvalidState();
        _security();
        deedHash = deedHash_;
        accepted = true;
        emit DeedAccepted(creditor, deedHash_, LOCK_ID, FACE);
    }

    /// @notice Ballet draws WETH borrowed on the creditor's Aave account with
    ///         the creditor's live delegation to this contract. Forwarded only
    ///         to Ballet.
    function draw(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered) revert Reentrant();
        if (!accepted || amount == 0) revert InvalidState();
        _security();

        uint256 allowance = IWethDebtToken(debtToken).borrowAllowance(creditor, address(this));
        if (allowance < amount) revert DelegationMissing();
        if (IWeth9(weth).balanceOf(aWeth) < amount) revert InsufficientLiquidity();

        (uint256 collateral, uint256 debt, uint256 available,, uint256 threshold, uint256 hfBefore) =
            IAaveWethPool(pool).getUserAccountData(creditor);
        if (hfBefore < MIN_HF) revert HealthFactorTooLow();
        if (collateral == 0 || threshold == 0 || threshold > 10_000) revert InsufficientCapacity();

        uint256 price = IAavePriceOracle(aaveOracle).getAssetPrice(weth);
        if (price == 0) revert InsufficientCapacity();
        uint256 drawBase = (amount * price + 1e18 - 1) / 1e18;
        if (available < drawBase || collateral * threshold < (debt + drawBase) * 15_000) revert InsufficientCapacity();

        entered = true;
        uint256 beforeHere = IWeth9(weth).balanceOf(address(this));
        uint256 beforeBallet = IWeth9(weth).balanceOf(BALLET);

        IAaveWethPool(pool).borrow(weth, amount, 2, 0, creditor);

        if (IWeth9(weth).balanceOf(address(this)) != beforeHere + amount) revert Settlement();
        if (IWethDebtToken(debtToken).borrowAllowance(creditor, address(this)) > allowance - amount) {
            revert Settlement();
        }
        (,,,,, uint256 hfAfter) = IAaveWethPool(pool).getUserAccountData(creditor);
        if (hfAfter < MIN_HF) revert HealthFactorTooLow();

        if (!IWeth9(weth).transfer(BALLET, amount)) revert Settlement();
        if (
            IWeth9(weth).balanceOf(BALLET) != beforeBallet + amount
                || IWeth9(weth).balanceOf(address(this)) != beforeHere
        ) revert Settlement();

        cumulativeDrawn += amount;
        entered = false;
        emit WethForwarded(creditor, BALLET, amount, hfBefore, hfAfter);
    }

    /// @notice The recorded deed security: lock 2 active, face 630 ETH, tokens
    ///         #636 and #640 minted and held by Ballet (zero expiry allowed).
    function _security() private view {
        (uint256[] memory ids, uint256 face, , , , bool active, ) = ILockVault(whale).getLock(LOCK_ID);
        if (!active || face != FACE || ids.length != 2) revert InvalidSecurity();
        if (!((ids[0] == RIGHT_A && ids[1] == RIGHT_B) || (ids[0] == RIGHT_B && ids[1] == RIGHT_A))) {
            revert InvalidSecurity();
        }
        if (IRightToken(nft).ownerOf(RIGHT_A) != BALLET || IRightToken(nft).ownerOf(RIGHT_B) != BALLET) {
            revert InvalidSecurity();
        }
    }

    /// @notice Read-only readiness view for the page.
    function readiness()
        external
        view
        returns (bool ready, uint256 allowance, uint256 liquidity, uint256 hf, uint256 price, bytes32 deed)
    {
        allowance = IWethDebtToken(debtToken).borrowAllowance(creditor, address(this));
        liquidity = IWeth9(weth).balanceOf(aWeth);
        (,,,,, hf) = IAaveWethPool(pool).getUserAccountData(creditor);
        price = IAavePriceOracle(aaveOracle).getAssetPrice(weth);
        deed = deedHash;
        ready = accepted && allowance > 0 && liquidity > 0 && hf >= MIN_HF && price > 0;
    }
}
