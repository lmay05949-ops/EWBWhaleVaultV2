// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IEWBMasterPool {
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf) external;
    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf) external returns (uint256);
    function getUserAccountData(address user)
        external
        view
        returns (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, uint256 ltv, uint256 hf);
    function getConfiguration(address asset) external view returns (uint256);
}
interface IEWBMasterErc20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
}
interface IEWBMasterOracle {
    function getFloorPriceETH() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
    function manualFloorSetAt() external view returns (uint256);
    function manualFloorMaxAge() external view returns (uint256);
    function useManualFloor() external view returns (bool);
}
interface IEWBMasterVault {
    function getLock(uint256 lockId)
        external
        view
        returns (uint256[] memory tokenIds, uint256 faceETH, uint256 faceUSD, uint256 lockedAt, uint256 expiresAt, bool active, string memory purpose);
}
interface IEWBMasterNft {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @title EWBMasterWrapper
/// @notice Non-proxy, no delegatecall. Ballet is controller and beneficiary.
///         Records the consolidated deed (9,309 unprinted rights) and borrows
///         Circle USDC variable from Aave V3 against the wrapper's own Aave
///         account, forwarding the USDC only to Ballet. Partial and full
///         repayment supported; release allowed only when debt is zero.
///         The existing ERC-20 layer tokens are the collateral representation
///         recorded for the deed; they are not Aave-listed and nothing here
///         claims they are.
contract EWBMasterWrapper {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant CIRCLE_USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant L1T_A = 0x5871F0C7890473004227906827F3D40e5Bb8732C;
    address public constant L1T_B = 0xbe56B4f4A9B25aB07bD4F7EB9bBE77ec7f357e38;
    address public constant L2T = 0x2D680db489086a45b2958CaE5BA19E4CF1d93042;
    address public constant L3T = 0x779fbf05fe5Cdef3F8E8edcA320d218B17e08c3d;
    uint256 public constant RIGHTS = 9309;
    uint256 public constant LOCK_ID = 2;
    uint256 public constant RIGHT_A = 636;
    uint256 public constant RIGHT_B = 640;
    uint256 public constant FACE = 630 ether;
    uint256 public constant MIN_HF = 1.5e18;
    uint256 public constant MAX_DRAW = 10_000e6;

    address public immutable pool;
    address public immutable usdc;
    address public immutable usdcDebt;
    address public immutable oracle;
    address public immutable whale;
    address public immutable nft;
    address public immutable creditor;

    bytes32 public deedHash;
    bytes32 public rightsRoot;
    bool public deedAccepted;
    uint256 public totalBorrowed;
    uint256 public totalRepaid;
    bool private entered;

    event DeedAccepted(address indexed creditor, bytes32 indexed deedHash, uint256 rights);
    event Borrowed(uint256 amount, uint256 hfBefore, uint256 hfAfter);
    event Repaid(uint256 amount, uint256 remaining);

    error Unauthorized();
    error Configuration();
    error InvalidState();
    error InvalidSecurity();
    error OracleUnavailable();
    error InsufficientCapacity();
    error HealthFactorTooLow();
    error Settlement();
    error Reentrant();

    constructor(address pool_, address usdc_, address usdcDebt_, address oracle_, address whale_, address nft_, address creditor_) {
        if (
            pool_ == address(0) || usdc_ == address(0) || usdcDebt_ == address(0) || oracle_ == address(0)
                || whale_ == address(0) || nft_ == address(0) || creditor_ == address(0) || creditor_ == BALLET
        ) revert Configuration();
        pool = pool_;
        usdc = usdc_;
        usdcDebt = usdcDebt_;
        oracle = oracle_;
        whale = whale_;
        nft = nft_;
        creditor = creditor_;
    }

    /// @notice The creditor accepts the consolidated deed on chain.
    function acceptDeed(bytes32 deedHash_, bytes32 rightsRoot_) external {
        if (msg.sender != creditor) revert Unauthorized();
        if (deedHash_ == bytes32(0) || rightsRoot_ == bytes32(0) || deedAccepted) revert InvalidState();
        _security();
        deedHash = deedHash_;
        rightsRoot = rightsRoot_;
        deedAccepted = true;
        emit DeedAccepted(creditor, deedHash_, RIGHTS);
    }

    /// @notice Ballet draws USDC on the wrapper's own Aave account, capped at
    ///         10,000 USDC, with HF >= 1.5 before and after.
    function borrowUsdc(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered || !deedAccepted || amount == 0 || amount > MAX_DRAW || totalBorrowed != 0) revert InvalidState();
        _security();
        _oracle();

        (uint256 collateral, uint256 debt, uint256 available,, uint256 threshold, uint256 hfBefore) =
            IEWBMasterPool(pool).getUserAccountData(address(this));
        if (hfBefore < MIN_HF) revert HealthFactorTooLow();
        if (collateral == 0 || threshold == 0 || threshold > 10_000) revert InsufficientCapacity();
        // Aave base currency is 8 decimals; the USDC principal is 6.
        uint256 drawBase = amount * 100;
        if (available < drawBase) revert InsufficientCapacity();
        if (collateral * threshold < (debt + drawBase) * 15_000) revert InsufficientCapacity();
        if (((IEWBMasterPool(pool).getConfiguration(usdc) >> 57) & 1) == 1) revert InsufficientCapacity();

        entered = true;
        uint256 beforeBallet = IEWBMasterErc20(usdc).balanceOf(BALLET);
        IEWBMasterPool(pool).borrow(usdc, amount, 2, 0, address(this));
        if (IEWBMasterErc20(usdc).balanceOf(address(this)) < amount) revert Settlement();
        (, , , , , uint256 hfAfter) = IEWBMasterPool(pool).getUserAccountData(address(this));
        if (hfAfter < MIN_HF) revert HealthFactorTooLow();
        if (!IEWBMasterErc20(usdc).transfer(BALLET, amount) || IEWBMasterErc20(usdc).balanceOf(BALLET) != beforeBallet + amount) {
            revert Settlement();
        }
        totalBorrowed += amount;
        entered = false;
        emit Borrowed(amount, hfBefore, hfAfter);
    }

    /// @notice Partial or full repayment: Ballet pays USDC, the wrapper repays
    ///         the wrapper's own Aave debt.
    function repay(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (amount == 0) revert InvalidState();
        uint256 owed = IEWBMasterErc20(usdcDebt).balanceOf(address(this));
        if (owed == 0) revert InvalidState();
        uint256 pay = amount > owed ? owed : amount;
        if (!IEWBMasterErc20(usdc).transferFrom(BALLET, address(this), pay)) revert Settlement();
        IEWBMasterErc20(usdc).approve(pool, pay);
        IEWBMasterPool(pool).repay(usdc, pay, 2, address(this));
        totalRepaid += pay;
        emit Repaid(pay, IEWBMasterErc20(usdcDebt).balanceOf(address(this)));
    }

    /// @notice Release of the deed is controlled by debt: only when no USDC
    ///         debt remains on the wrapper's Aave account.
    function releaseAllowed() external view returns (bool) {
        return deedAccepted && IEWBMasterErc20(usdcDebt).balanceOf(address(this)) == 0;
    }

    function outstanding() external view returns (uint256) {
        return IEWBMasterErc20(usdcDebt).balanceOf(address(this));
    }

    function readiness()
        external
        view
        returns (bool ready, uint256 hf, uint256 floorETH, uint256 ethUsd, uint256 owed, bytes32 deed)
    {
        (uint256 collateral, , uint256 available, , , uint256 hfNow) = IEWBMasterPool(pool).getUserAccountData(address(this));
        hf = hfNow;
        floorETH = IEWBMasterOracle(oracle).getFloorPriceETH();
        ethUsd = IEWBMasterOracle(oracle).getETHUSDPrice();
        owed = IEWBMasterErc20(usdcDebt).balanceOf(address(this));
        deed = deedHash;
        ready = deedAccepted && rightsRoot != bytes32(0) && collateral != 0 && available != 0 && hf >= MIN_HF && floorETH > 0 && ethUsd > 0;
    }

    function _security() private view {
        (uint256[] memory ids, uint256 face, , , , bool active, ) = IEWBMasterVault(whale).getLock(LOCK_ID);
        if (!active || face != FACE || ids.length != 2) revert InvalidSecurity();
        if (!((ids[0] == RIGHT_A && ids[1] == RIGHT_B) || (ids[0] == RIGHT_B && ids[1] == RIGHT_A))) revert InvalidSecurity();
        if (IEWBMasterNft(nft).ownerOf(RIGHT_A) != BALLET || IEWBMasterNft(nft).ownerOf(RIGHT_B) != BALLET) revert InvalidSecurity();
    }

    function _oracle() private view {
        uint256 setAt = IEWBMasterOracle(oracle).manualFloorSetAt();
        uint256 maxAge = IEWBMasterOracle(oracle).manualFloorMaxAge();
        if (IEWBMasterOracle(oracle).useManualFloor()) {
            if (setAt == 0 || maxAge == 0 || block.timestamp < setAt || block.timestamp - setAt > maxAge) {
                revert OracleUnavailable();
            }
        }
        if (IEWBMasterOracle(oracle).getETHUSDPrice() == 0) revert OracleUnavailable();
        if (IEWBMasterOracle(oracle).getFloorPriceETH() == 0) revert OracleUnavailable();
    }
}
