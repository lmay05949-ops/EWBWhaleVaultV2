// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "../contracts/EWBAaveDebtLinkedLock.sol";
import "../contracts/EWBDrawdownDelegatee.sol";

interface VmAaveDebtLock {
    function prank(address sender) external;
    function deal(address who, uint256 balance) external;
    function warp(uint256 timestamp) external;
    function expectRevert(bytes4 selector) external;
    function expectPartialRevert(bytes4 selector) external;
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function setEvmVersion(string calldata evm) external;
}

interface IPoolDebtLock {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode)
        external;

    function borrow(
        address asset,
        uint256 amount,
        uint256 interestRateMode,
        uint16 referralCode,
        address onBehalfOf
    ) external;

    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf)
        external
        returns (uint256);

    function liquidationCall(
        address collateralAsset,
        address debtAsset,
        address user,
        uint256 debtToCover,
        bool receiveAToken
    ) external;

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

interface IDebtTokenDebtLock {
    function balanceOf(address account) external view returns (uint256);
    function approveDelegation(address delegatee, uint256 amount) external;
}

interface IERC20DebtLock {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

interface IWETHDebtLock {
    function deposit() external payable;
}

/// @notice Fork proof for the Aave debt-linked ERC-6551 lock. The lock creates
///         one ERC-6551 account, blocks its execute path while active, and
///         releases only after the 365-day term and actual Aave variable debt
///         both reach zero. Aave liquidation is never blocked because Aave does
///         not call execute. Fork-only: no signature, no broadcast.
contract AaveDebtLinkedLockForkTest {
    VmAaveDebtLock private constant vm =
        VmAaveDebtLock(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address private constant A_USDC = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
    address private constant A_WETH = 0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8;

    uint256 private constant TOKEN_ID = 636;
    uint256 private constant COLLATERAL = 30 ether;
    uint256 private constant ONE_USDC = 1e6;

    event Debug(string key, uint256 value);

    struct Setup {
        EWBAaveDebtLinkedLock lock;
        EWBDrawdownDelegatee delegatee;
        address account;
    }

    function _fork() private {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        vm.setEvmVersion("cancun");
    }

    function _approveDelegation(
        address account,
        address delegatee,
        uint256 amount
    ) private {
        vm.prank(OWNER);
        AaveDebtLinkedAccount(payable(account)).execute(
            USDC_DEBT,
            0,
            abi.encodeWithSelector(
                IDebtTokenDebtLock.approveDelegation.selector, delegatee, amount
            ),
            0
        );
    }

    function _setup(
        uint256 borrowCap,
        uint256 delegationAmount
    ) private returns (Setup memory s) {
        s.lock = new EWBAaveDebtLinkedLock(OWNER);
        vm.prank(OWNER);
        s.account = s.lock.createAccount(TOKEN_ID);
        vm.deal(s.account, COLLATERAL + 1 ether);

        vm.prank(OWNER);
        AaveDebtLinkedAccount(payable(s.account)).execute(
            WETH,
            COLLATERAL,
            abi.encodeWithSelector(IWETHDebtLock.deposit.selector),
            0
        );
        vm.prank(OWNER);
        AaveDebtLinkedAccount(payable(s.account)).execute(
            WETH,
            0,
            abi.encodeWithSelector(IERC20DebtLock.approve.selector, POOL, COLLATERAL),
            0
        );
        vm.prank(OWNER);
        AaveDebtLinkedAccount(payable(s.account)).execute(
            POOL,
            0,
            abi.encodeWithSelector(
                IPoolDebtLock.supply.selector, WETH, COLLATERAL, s.account, uint16(0)
            ),
            0
        );

        s.delegatee = new EWBDrawdownDelegatee(OWNER, OWNER);
        vm.prank(OWNER);
        s.delegatee.setBorrowCap(borrowCap);
        _approveDelegation(s.account, address(s.delegatee), delegationAmount);
    }

    function _startLock(Setup memory s) private {
        vm.prank(OWNER);
        s.lock.lock(TOKEN_ID);
    }

    function _borrow(Setup memory s, uint256 amount) private {
        vm.prank(OWNER);
        s.delegatee.borrowFor(s.account, amount);
    }

    function _forward(Setup memory s, uint256 amount) private {
        vm.prank(OWNER);
        s.delegatee.forwardUSDC(amount);
    }

    function _fundDelegatee(Setup memory s, uint256 amount) private {
        vm.prank(A_USDC);
        IERC20DebtLock(USDC).transfer(address(s.delegatee), amount);
    }

    function testForkBorrowForwardAndLockedCollateral() public {
        _fork();
        if (block.chainid != 1) return;

        Setup memory s = _setup(10_000 * ONE_USDC, 10_000 * ONE_USDC);
        _startLock(s);
        require(s.lock.locked(s.account), "account not locked");

        uint256 recipientBefore = IERC20DebtLock(USDC).balanceOf(OWNER);
        _borrow(s, 10_000 * ONE_USDC);
        _forward(s, 10_000 * ONE_USDC);

        require(
            IERC20DebtLock(USDC).balanceOf(OWNER) == recipientBefore + 10_000 * ONE_USDC,
            "USDC not forwarded"
        );
        require(s.lock.debtOf(s.account) >= 10_000 * ONE_USDC, "no Aave debt");
        require(!s.lock.canRelease(TOKEN_ID), "can release with debt");

        vm.prank(OWNER);
        vm.expectRevert(AaveDebtLinkedAccount.Locked.selector);
        AaveDebtLinkedAccount(payable(s.account)).execute(WETH, 0, "", 0);
    }

    function testForkReleaseBlockedWhileDebtOutstanding() public {
        _fork();
        if (block.chainid != 1) return;

        Setup memory s = _setup(10_000 * ONE_USDC, 10_000 * ONE_USDC);
        _startLock(s);
        _borrow(s, 10_000 * ONE_USDC);

        vm.warp(block.timestamp + 365 days);
        require(!s.lock.canRelease(TOKEN_ID), "can release with debt");

        uint256 debt = s.lock.debtOf(s.account);
        vm.prank(OWNER);
        vm.expectPartialRevert(EWBAaveDebtLinkedLock.DebtOutstanding.selector);
        s.lock.release(TOKEN_ID);

        _fundDelegatee(s, debt);
        vm.prank(OWNER);
        s.delegatee.repayFor(s.account, debt);
        require(s.lock.debtOf(s.account) == 0, "residual Aave debt");
        require(s.delegatee.totalOutstanding() == 0, "bridge outstanding not zero");
        require(s.lock.canRelease(TOKEN_ID), "cannot release after repay");

        vm.prank(OWNER);
        s.lock.release(TOKEN_ID);
        require(!s.lock.locked(s.account), "account still locked");
    }

    function testForkPrematureReleaseAfterFullRepayment() public {
        _fork();
        if (block.chainid != 1) return;

        Setup memory s = _setup(10_000 * ONE_USDC, 10_000 * ONE_USDC);
        _startLock(s);
        _borrow(s, 10_000 * ONE_USDC);

        uint256 debt = s.lock.debtOf(s.account);
        _fundDelegatee(s, debt);
        vm.prank(OWNER);
        s.delegatee.repayFor(s.account, debt);
        require(s.lock.debtOf(s.account) == 0, "debt not repaid");
        require(!s.lock.canRelease(TOKEN_ID), "can release before term");

        vm.prank(OWNER);
        vm.expectPartialRevert(EWBAaveDebtLinkedLock.LockNotExpired.selector);
        s.lock.release(TOKEN_ID);

        vm.warp(block.timestamp + 365 days);
        require(s.lock.canRelease(TOKEN_ID), "cannot release after term");
        vm.prank(OWNER);
        s.lock.release(TOKEN_ID);
        require(!s.lock.locked(s.account), "account still locked");
    }

    function testForkPartialRepaymentAfter30Days() public {
        _fork();
        if (block.chainid != 1) return;

        Setup memory s = _setup(10_000 * ONE_USDC, 10_000 * ONE_USDC);
        _startLock(s);
        _borrow(s, 10_000 * ONE_USDC);
        vm.warp(block.timestamp + 30 days);

        uint256 debtBefore = s.lock.debtOf(s.account);
        uint256 trackedBefore = s.delegatee.outstanding(s.account);
        require(debtBefore > trackedBefore, "no interest accrued");
        uint256 interest = debtBefore - trackedBefore;

        uint256 amount = 5_000 * ONE_USDC;
        _fundDelegatee(s, amount);
        vm.prank(OWNER);
        s.delegatee.repayFor(s.account, amount);

        uint256 debtAfter = s.lock.debtOf(s.account);
        uint256 repaid = debtBefore - debtAfter;
        uint256 principalPaid = repaid > interest ? repaid - interest : 0;
        uint256 expected = trackedBefore - principalPaid;
        emit Debug("debtBefore", debtBefore);
        emit Debug("trackedBefore", trackedBefore);
        emit Debug("interest", interest);
        emit Debug("debtAfter", debtAfter);
        emit Debug("repaid", repaid);
        emit Debug("principalPaid", principalPaid);
        emit Debug("expected", expected);
        emit Debug("outstanding", s.delegatee.outstanding(s.account));
        emit Debug("totalOutstanding", s.delegatee.totalOutstanding());
        require(s.delegatee.outstanding(s.account) == expected, "principal accounting");
        require(s.delegatee.totalOutstanding() == expected, "total accounting");
    }

    function testForkAaveLiquidationRightsPreserved() public {
        _fork();
        if (block.chainid != 1) return;

        Setup memory s = _setup(24_000 * ONE_USDC, 24_000 * ONE_USDC);
        _startLock(s);
        _borrow(s, 24_000 * ONE_USDC);

        vm.warp(block.timestamp + 40 * 365 days);
        uint256 hf = s.delegatee.healthFactor(s.account);
        require(hf < 1e18, "account is not liquidatable");

        address liquidator = address(0xB0B);
        uint256 aWethBefore = IERC20DebtLock(A_WETH).balanceOf(s.account);
        vm.prank(A_USDC);
        IERC20DebtLock(USDC).transfer(liquidator, 1_000 * ONE_USDC);
        vm.prank(liquidator);
        IERC20DebtLock(USDC).approve(POOL, 1_000 * ONE_USDC);
        vm.prank(liquidator);
        IPoolDebtLock(POOL).liquidationCall(
            WETH, USDC, s.account, 1_000 * ONE_USDC, false
        );

        uint256 aWethAfter = IERC20DebtLock(A_WETH).balanceOf(s.account);
        require(aWethAfter < aWethBefore, "Aave did not seize collateral");
        require(s.lock.locked(s.account), "lock cleared during liquidation");
    }
}
