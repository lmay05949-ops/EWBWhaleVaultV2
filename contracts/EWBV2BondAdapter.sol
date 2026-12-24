// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IV2VaultBond {
    function getLock(uint256 lockId)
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
        );

    function tokenIdLocked(uint256 tokenId) external view returns (bool);
    function tokenIdToLockId(uint256 tokenId) external view returns (uint256);
}

interface ICollectionBond {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IERC20Bond {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IPoolBond {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);
    function borrow(address asset, uint256 amount, uint256 rateMode, uint16 referralCode, address onBehalfOf) external;
    function repay(address asset, uint256 amount, uint256 rateMode, address onBehalfOf)
        external
        returns (uint256);
    function getUserAccountData(address user)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

interface IDebtTokenBond {
    function borrowAllowance(address from, address to) external view returns (uint256);
}

/// @title EWBV2BondAdapter
/// @notice Independent borrowing route over the existing V2 lock (lock ID 2,
///         tokens 636 and 640, 630 ETH recorded face). It does not touch the
///         immutable V1 Minting Rights Vault, creates no ERC-6551 account,
///         moves no NFT and unlocks nothing. The recorded 630 ETH face is
///         recognised as contractual face, never as funded collateral: the
///         Aave position is funded separately (WETH supplied to this adapter's
///         own Aave account, or an independently funded delegator's account
///         with a USDC credit delegation). Direct settlement pays USDC to
///         OWNER. Read-only until the owner calls; nothing is signed here.
contract EWBV2BondAdapter {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;

    uint256 public constant LOCK_ID = 2;
    uint256 public constant TOKEN_A = 636;
    uint256 public constant TOKEN_B = 640;
    uint256 public constant MIN_HEALTH_FACTOR = 2e18;

    address public immutable vault;
    address public immutable settlement;

    uint256 public totalBorrowedUsdc;
    uint256 public outstandingUsdc;
    bool public defaulted;
    address public lastBorrower;
    mapping(address => uint256) public outstandingByBorrower;

    event CollateralWithdrawn(uint256 amountWeth);

    event CollateralSupplied(uint256 amountWeth);
    event Borrowed(
        uint256 amountUsdc,
        address onBehalfOf,
        uint256 recordedFaceETH,
        uint256 healthFactor
    );
    event Repaid(uint256 amountUsdc, uint256 outstandingUsdc);
    event Defaulted(uint256 outstandingUsdc);
    event Recovered(uint256 amountUsdc, uint256 outstandingUsdc);

    error NotOwner();
    error NotConfigured();
    error LockIntegrityFailed();
    error UnauthorisedDelegator(address onBehalfOf);
    error DelegationMissing(uint256 allowance, uint256 needed);
    error CapacityExceeded(uint256 amountUsdc, uint256 availableUsdc);
    error HealthFactorTooLow(uint256 healthFactor);
    error ZeroAmount();
    error NothingOutstanding();
    error NotDefaulted();
    error TransferFailed();

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    /// @param vault_ the V2 vault that holds lock ID 2 (0x7B9f…9A08)
    /// @param settlement_ the USDC settlement address (0xc82A…46cf)
    constructor(address vault_, address settlement_) {
        if (vault_ == address(0) || settlement_ != OWNER) revert NotConfigured();
        vault = vault_;
        settlement = settlement_;
    }

    /// @notice The lock read, as the V2 vault itself answers it: active, two
    ///         tokens 636 and 640, both locked under lock ID 2 and both still
    ///         held by the owner wallet. The returned face is the recorded
    ///         contractual value (630 ETH), not a balance.
    function lockOk() public view returns (bool, uint256 faceEth) {
        uint256[] memory ids;
        uint256 lockedAt;
        bool active;
        (ids, faceEth,, lockedAt,, active,) = IV2VaultBond(vault).getLock(LOCK_ID);
        if (lockedAt == 0 || !active || ids.length != 2) return (false, faceEth);
        bool pair = (ids[0] == TOKEN_A && ids[1] == TOKEN_B)
            || (ids[0] == TOKEN_B && ids[1] == TOKEN_A);
        if (!pair) return (false, faceEth);
        for (uint256 i = 0; i < ids.length; i++) {
            uint256 id = ids[i];
            if (id != TOKEN_A && id != TOKEN_B) return (false, faceEth);
            if (!IV2VaultBond(vault).tokenIdLocked(id)) return (false, faceEth);
            if (IV2VaultBond(vault).tokenIdToLockId(id) != LOCK_ID) return (false, faceEth);
            if (ICollectionBond(COLLECTION).ownerOf(id) != OWNER) return (false, faceEth);
        }
        return (true, faceEth);
    }

    /// @notice Funded collateral on this adapter's own Aave account: supply
    ///         WETH the adapter already holds. The face value never supplies
    ///         anything by itself.
    function supplyCollateral(uint256 amountWeth) external onlyOwner {
        if (amountWeth == 0) revert ZeroAmount();
        if (IERC20Bond(WETH).balanceOf(address(this)) < amountWeth) revert CapacityExceeded(amountWeth, 0);
        IERC20Bond(WETH).approve(POOL, amountWeth);
        IPoolBond(POOL).supply(WETH, amountWeth, address(this), 0);
        emit CollateralSupplied(amountWeth);
    }

    /// @notice USDC available to borrow on an account, in USDC base units
    ///         (Aave base currency is 8 decimals: /100).
    function availableUsdc(address onBehalfOf) public view returns (uint256) {
        (,, uint256 availableBorrowsBase,,,) = IPoolBond(POOL).getUserAccountData(onBehalfOf);
        return availableBorrowsBase / 100;
    }

    /// @notice Projected health factor after drawing `amountUsdc` more on the
    ///         account: (collateral × liquidation threshold) / (debt + drawn),
    ///         1e18 scaled. Max uint256 when no debt would stand.
    function projectedHealthFactor(address onBehalfOf, uint256 amountUsdc)
        public
        view
        returns (uint256)
    {
        (uint256 collateralBase, uint256 debtBase,, uint256 liquidationThreshold,,) =
            IPoolBond(POOL).getUserAccountData(onBehalfOf);
        uint256 newDebt = debtBase + amountUsdc * 100;
        if (newDebt == 0) return type(uint256).max;
        return (collateralBase * liquidationThreshold / 10000) * 1e18 / newDebt;
    }

    /// @notice Draw USDC and settle it straight to the owner wallet. Either on
    ///         this adapter's own account (funded WETH collateral) or on an
    ///         independently funded delegator that has granted this adapter a
    ///         USDC variable-debt delegation. The 2.0 minimum health factor
    ///         and the Aave capacity are both checked before the draw.
    function borrow(uint256 amountUsdc, address onBehalfOf) external onlyOwner {
        if (amountUsdc == 0) revert ZeroAmount();
        (bool ok,) = lockOk();
        if (!ok) revert LockIntegrityFailed();
        bool own = onBehalfOf == address(this);
        if (!own) {
            uint256 allowance = IDebtTokenBond(USDC_DEBT).borrowAllowance(onBehalfOf, address(this));
            if (allowance < amountUsdc) revert DelegationMissing(allowance, amountUsdc);
        }
        uint256 available = availableUsdc(onBehalfOf);
        if (amountUsdc > available) revert CapacityExceeded(amountUsdc, available);
        uint256 hf = projectedHealthFactor(onBehalfOf, amountUsdc);
        if (hf < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(hf);

        IPoolBond(POOL).borrow(USDC, amountUsdc, 2, 0, onBehalfOf);
        if (!IERC20Bond(USDC).transfer(settlement, amountUsdc)) revert TransferFailed();
        totalBorrowedUsdc += amountUsdc;
        outstandingUsdc += amountUsdc;
        outstandingByBorrower[onBehalfOf] += amountUsdc;
        lastBorrower = onBehalfOf;
        emit Borrowed(amountUsdc, onBehalfOf, 630 ether, hf);
    }

    /// @notice Withdraw supplied WETH, subject to the 2.0 health floor: the
    ///         withdraw reverts if the post-withdraw health factor is below it.
    function withdrawCollateral(uint256 amountWeth) external onlyOwner {
        if (amountWeth == 0) revert ZeroAmount();
        IPoolBond(POOL).withdraw(WETH, amountWeth, address(this));
        (,,,,, uint256 hf) = IPoolBond(POOL).getUserAccountData(address(this));
        if (hf < MIN_HEALTH_FACTOR) revert HealthFactorTooLow(hf);
        emit CollateralWithdrawn(amountWeth);
    }

    /// @notice Repay from USDC this adapter holds, on the borrower account;
    ///         the actual amount Aave returns is what the books reduce by.
    function repay(uint256 amountUsdc, address onBehalfOf) external onlyOwner {
        if (outstandingUsdc == 0) revert NothingOutstanding();
        uint256 amount = amountUsdc > outstandingUsdc ? outstandingUsdc : amountUsdc;
        if (IERC20Bond(USDC).balanceOf(address(this)) < amount) revert CapacityExceeded(amount, 0);
        IERC20Bond(USDC).approve(POOL, amount);
        uint256 paid = IPoolBond(POOL).repay(USDC, amount, 2, onBehalfOf);
        if (paid > outstandingUsdc) paid = outstandingUsdc;
        outstandingUsdc -= paid;
        uint256 b = outstandingByBorrower[onBehalfOf];
        outstandingByBorrower[onBehalfOf] = b > paid ? b - paid : 0;
        emit Repaid(paid, outstandingUsdc);
    }

    /// @notice Default and recovery are records only: no NFT moves, no lock
    ///         unlocks, no USDC moves. The V2 lock stays preserved as it is.
    function markDefault() external onlyOwner {
        if (outstandingUsdc == 0) revert NothingOutstanding();
        defaulted = true;
        emit Defaulted(outstandingUsdc);
    }

    function recordRecovery(uint256 amountUsdc) external onlyOwner {
        if (!defaulted) revert NotDefaulted();
        uint256 amount = amountUsdc > outstandingUsdc ? outstandingUsdc : amountUsdc;
        outstandingUsdc -= amount;
        address b = lastBorrower;
        if (b != address(0)) {
            uint256 bb = outstandingByBorrower[b];
            outstandingByBorrower[b] = bb > amount ? bb - amount : 0;
        }
        emit Recovered(amount, outstandingUsdc);
    }
}
