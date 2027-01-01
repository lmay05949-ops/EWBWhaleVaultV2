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
interface IEWBMasterDebt {
    function borrowAllowance(address from, address to) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function POOL() external view returns (address);
    function UNDERLYING_ASSET_ADDRESS() external view returns (address);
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
interface IEWBMasterDeedAccount {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
    function owner() external view returns (address);
}

/// @title EWBMasterWrapper
/// @notice Non-proxy, no delegatecall. Ballet is the Aave V3 delegator and the
///         sole drawdown authority and settlement beneficiary: Ballet supplies
///         the collateral on its own Aave account, delegates borrowing to this
///         wrapper on the USDC/WETH variable debt tokens, and this wrapper
///         borrows on Ballet's behalf (variable mode) and forwards the asset to
///         Ballet. Repayment is made on Ballet's behalf. The deed (ERC-6551
///         account #636, lock 2, 9,309-right root) is separate from trademark
///         licensing and is released only with no debt and no liquidation.
contract EWBMasterWrapper {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant RIGHTS = 9309;
    uint256 public constant LOCK_ID = 2;
    uint256 public constant RIGHT_A = 636;
    uint256 public constant RIGHT_B = 640;
    uint256 public constant FACE = 630 ether;
    uint256 public constant MIN_HF = 1.5e18;
    uint256 public constant MAX_USDC_DRAW = 10_000e6;

    address public immutable pool;
    address public immutable usdc;
    address public immutable usdcDebt;
    address public immutable weth;
    address public immutable wethDebt;
    address public immutable oracle;
    address public immutable whale;
    address public immutable nft;
    address public immutable deedAccount;
    address public immutable creditor;

    bytes32 public deedHash;
    bytes32 public rightsRoot;
    bool public deedAccepted;
    bool public defaulted;
    bool public liquidated;
    bool public released;
    uint256 public owedUsdc;
    uint256 public owedWeth;
    bool private entered;

    event DeedAccepted(address indexed creditor, bytes32 indexed deedHash, bytes32 rightsRoot);
    event Borrowed(address indexed asset, uint256 amount, uint256 hfBefore, uint256 hfAfter);
    event Repaid(address indexed asset, uint256 amount);
    event DefaultMarked(address indexed by);
    event Liquidated(address indexed by);
    event DeedReleased(address indexed by);

    error Unauthorized();
    error Configuration();
    error InvalidState();
    error InvalidSecurity();
    error DelegationMissing();
    error OracleUnavailable();
    error InsufficientCapacity();
    error HealthFactorTooLow();
    error Settlement();
    error Reentrant();

    constructor(
        address pool_,
        address usdc_,
        address usdcDebt_,
        address weth_,
        address wethDebt_,
        address oracle_,
        address whale_,
        address nft_,
        address deedAccount_,
        address creditor_
    ) {
        if (
            pool_ == address(0) || usdc_ == address(0) || usdcDebt_ == address(0) || weth_ == address(0)
                || wethDebt_ == address(0) || oracle_ == address(0) || whale_ == address(0) || nft_ == address(0)
                || deedAccount_ == address(0) || creditor_ == address(0) || creditor_ == BALLET
        ) revert Configuration();
        if (IEWBMasterDebt(usdcDebt_).POOL() != pool_ || IEWBMasterDebt(usdcDebt_).UNDERLYING_ASSET_ADDRESS() != usdc_) {
            revert Configuration();
        }
        if (IEWBMasterDebt(wethDebt_).POOL() != pool_ || IEWBMasterDebt(wethDebt_).UNDERLYING_ASSET_ADDRESS() != weth_) {
            revert Configuration();
        }
        pool = pool_;
        usdc = usdc_;
        usdcDebt = usdcDebt_;
        weth = weth_;
        wethDebt = wethDebt_;
        oracle = oracle_;
        whale = whale_;
        nft = nft_;
        deedAccount = deedAccount_;
        creditor = creditor_;
    }

    function acceptDeed(bytes32 deedHash_, bytes32 rightsRoot_) external {
        if (msg.sender != creditor) revert Unauthorized();
        if (deedHash_ == bytes32(0) || rightsRoot_ == bytes32(0) || deedAccepted) revert InvalidState();
        _security();
        deedHash = deedHash_;
        rightsRoot = rightsRoot_;
        deedAccepted = true;
        emit DeedAccepted(creditor, deedHash_, rightsRoot_);
    }

    function verifyRight(uint256 tokenId, bytes32[] calldata proof) public view returns (bool) {
        bytes32 node = keccak256(abi.encodePacked(tokenId));
        for (uint256 i = 0; i < proof.length; i++) {
            bytes32 p = proof[i];
            node = node <= p ? keccak256(abi.encodePacked(node, p)) : keccak256(abi.encodePacked(p, node));
        }
        return rightsRoot != bytes32(0) && node == rightsRoot;
    }

    /// @notice Ballet draws USDC borrowed on Ballet's own Aave account under the
    ///         delegation Ballet granted to this wrapper; forwarded to Ballet.
    ///         No new draw once the creditor has marked default or the deed has
    ///         been released.
    function borrowUsdc(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered || !deedAccepted || defaulted || liquidated || released || amount == 0 || amount > MAX_USDC_DRAW) {
            revert InvalidState();
        }
        _security();
        _oracle();
        entered = true;
        _borrow(usdc, usdcDebt, amount, amount * 100);
        owedUsdc += amount;
        entered = false;
    }

    /// @notice Ballet draws WETH on Ballet's own Aave account under delegation.
    function borrowWeth(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered || !deedAccepted || defaulted || liquidated || released || amount == 0) revert InvalidState();
        _security();
        _oracle();
        uint256 drawBase = (amount * IEWBMasterOracle(oracle).getETHUSDPrice()) / 1e28;
        entered = true;
        _borrow(weth, wethDebt, amount, drawBase);
        owedWeth += amount;
        entered = false;
    }

    /// @notice Ballet repays its own Aave USDC debt through the wrapper. The
    ///         amount is capped at the live variable debt and may be
    ///         `type(uint256).max` to settle it whole, interest included.
    function repay(uint256 amount) external {
        if (msg.sender != BALLET || amount == 0) revert InvalidState();
        uint256 debt = IEWBMasterDebt(usdcDebt).balanceOf(BALLET);
        if (debt == 0) revert InvalidState();
        uint256 pay = amount > debt ? debt : amount;
        uint256 repaid = _repay(usdc, pay);
        if (repaid >= owedUsdc || IEWBMasterDebt(usdcDebt).balanceOf(BALLET) == 0) {
            owedUsdc = 0;
        } else {
            owedUsdc -= repaid;
        }
    }

    function repayWeth(uint256 amount) external {
        if (msg.sender != BALLET || amount == 0) revert InvalidState();
        uint256 debt = IEWBMasterDebt(wethDebt).balanceOf(BALLET);
        if (debt == 0) revert InvalidState();
        uint256 pay = amount > debt ? debt : amount;
        uint256 repaid = _repay(weth, pay);
        if (repaid >= owedWeth || IEWBMasterDebt(wethDebt).balanceOf(BALLET) == 0) {
            owedWeth = 0;
        } else {
            owedWeth -= repaid;
        }
    }

    function markDefault() external {
        if (msg.sender != creditor) revert Unauthorized();
        if (!deedAccepted || defaulted || released || (owedUsdc == 0 && owedWeth == 0)) revert InvalidState();
        defaulted = true;
        emit DefaultMarked(msg.sender);
    }

    function liquidateDeed() external {
        if (msg.sender != creditor) revert Unauthorized();
        if (!defaulted || liquidated || released || (owedUsdc == 0 && owedWeth == 0)) revert InvalidState();
        liquidated = true;
        emit Liquidated(msg.sender);
    }

    /// @notice Ballet releases the deed only with no debt, no default and no
    ///         liquidation; the creditor may also release after a default.
    function releaseDeed() external {
        if (msg.sender != BALLET && msg.sender != creditor) revert Unauthorized();
        if (!_canRelease(msg.sender == creditor)) revert InvalidState();
        released = true;
        emit DeedReleased(msg.sender);
    }

    function releaseAllowed() public view returns (bool) {
        return _canRelease(false);
    }

    function _canRelease(bool creditorWaivesDefault) private view returns (bool) {
        if (!deedAccepted || liquidated || released) return false;
        if (owedUsdc != 0 || owedWeth != 0) return false;
        if (IEWBMasterDebt(usdcDebt).balanceOf(BALLET) != 0 || IEWBMasterDebt(wethDebt).balanceOf(BALLET) != 0) {
            return false;
        }
        return !defaulted || creditorWaivesDefault;
    }

    /// @notice Ballet's live Aave variable debt for the two assets, interest
    ///         included. The deed stays held while either is non-zero.
    function liveDebt() external view returns (uint256 usdcOnBallet, uint256 wethOnBallet) {
        return (IEWBMasterDebt(usdcDebt).balanceOf(BALLET), IEWBMasterDebt(wethDebt).balanceOf(BALLET));
    }

    function outstanding() public view returns (uint256, uint256) {
        return (owedUsdc, owedWeth);
    }

    function outstanding18() public view returns (uint256) {
        return owedUsdc * 1e12 + owedWeth;
    }

    function readiness()
        external
        view
        returns (bool ready, uint256 hf, uint256 floorETH, uint256 ethUsd, uint256 owed, bytes32 deed)
    {
        (uint256 collateral, , uint256 available, , , uint256 hfNow) = IEWBMasterPool(pool).getUserAccountData(BALLET);
        hf = hfNow;
        floorETH = IEWBMasterOracle(oracle).getFloorPriceETH();
        ethUsd = IEWBMasterOracle(oracle).getETHUSDPrice();
        owed = outstanding18();
        deed = deedHash;
        ready = deedAccepted && rightsRoot != bytes32(0) && !defaulted && !liquidated && !released && collateral != 0
            && available != 0 && hf >= MIN_HF && floorETH > 0 && ethUsd > 0;
    }

    // ── internals ──

    function _borrow(address asset, address debtToken, uint256 amount, uint256 drawBase) private {
        uint256 allowance = IEWBMasterDebt(debtToken).borrowAllowance(BALLET, address(this));
        if (allowance < amount) revert DelegationMissing();
        (uint256 collateral, uint256 debt, uint256 available, uint256 threshold, , uint256 hfBefore) =
            IEWBMasterPool(pool).getUserAccountData(BALLET);
        if (hfBefore < MIN_HF) revert HealthFactorTooLow();
        if (collateral == 0 || threshold == 0 || threshold > 10_000) revert InsufficientCapacity();
        if (available < drawBase) revert InsufficientCapacity();
        if (collateral * threshold < (debt + drawBase) * 15_000) revert InsufficientCapacity();
        uint256 cfg = IEWBMasterPool(pool).getConfiguration(asset);
        if (((cfg >> 56) & 1) == 0 || ((cfg >> 57) & 1) == 1 || ((cfg >> 58) & 1) == 0 || ((cfg >> 60) & 1) == 1) {
            revert InsufficientCapacity();
        }

        uint256 beforeBallet = IEWBMasterErc20(asset).balanceOf(BALLET);
        IEWBMasterPool(pool).borrow(asset, amount, 2, 0, BALLET);
        if (IEWBMasterErc20(asset).balanceOf(address(this)) < amount) revert Settlement();
        if (IEWBMasterDebt(debtToken).borrowAllowance(BALLET, address(this)) > allowance - amount) revert Settlement();
        (, , , , , uint256 hfAfter) = IEWBMasterPool(pool).getUserAccountData(BALLET);
        if (hfAfter < MIN_HF) revert HealthFactorTooLow();
        if (!IEWBMasterErc20(asset).transfer(BALLET, amount) || IEWBMasterErc20(asset).balanceOf(BALLET) != beforeBallet + amount) {
            revert Settlement();
        }
        emit Borrowed(asset, amount, hfBefore, hfAfter);
    }

    function _repay(address asset, uint256 pay) private returns (uint256) {
        if (!IEWBMasterErc20(asset).transferFrom(BALLET, address(this), pay)) revert Settlement();
        IEWBMasterErc20(asset).approve(pool, pay);
        uint256 repaid = IEWBMasterPool(pool).repay(asset, pay, 2, BALLET);
        if (repaid < pay && !IEWBMasterErc20(asset).transfer(BALLET, pay - repaid)) revert Settlement();
        emit Repaid(asset, repaid);
        return repaid;
    }

    function _security() private view {
        (uint256[] memory ids, uint256 face, , , , bool active, ) = IEWBMasterVault(whale).getLock(LOCK_ID);
        if (!active || face != FACE || ids.length != 2) revert InvalidSecurity();
        if (!((ids[0] == RIGHT_A && ids[1] == RIGHT_B) || (ids[0] == RIGHT_B && ids[1] == RIGHT_A))) revert InvalidSecurity();
        if (IEWBMasterNft(nft).ownerOf(RIGHT_A) != BALLET || IEWBMasterNft(nft).ownerOf(RIGHT_B) != BALLET) revert InvalidSecurity();
        (uint256 chainId, address tokenContract, uint256 tokenId) = IEWBMasterDeedAccount(deedAccount).token();
        if (chainId != block.chainid || tokenContract != nft || tokenId != RIGHT_A) revert InvalidSecurity();
        if (IEWBMasterDeedAccount(deedAccount).owner() != BALLET) revert InvalidSecurity();
    }

    function _oracle() private view {
        if (IEWBMasterOracle(oracle).useManualFloor()) {
            uint256 setAt = IEWBMasterOracle(oracle).manualFloorSetAt();
            uint256 maxAge = IEWBMasterOracle(oracle).manualFloorMaxAge();
            if (setAt == 0 || maxAge == 0 || block.timestamp < setAt || block.timestamp - setAt > maxAge) {
                revert OracleUnavailable();
            }
        }
        if (IEWBMasterOracle(oracle).getETHUSDPrice() == 0 || IEWBMasterOracle(oracle).getFloorPriceETH() == 0) {
            revert OracleUnavailable();
        }
    }
}
