// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBDrawdownDelegatee.sol";
import "../contracts/EWBTokenBoundAccount.sol";

interface VmFork {
    function prank(address sender) external;
    function deal(address who, uint256 balance) external;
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
    function getBlockNumber() external returns (uint256);
}

interface IRegistry6551 {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address account);
}

interface IERC721Owner6551 {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IWeth6551 {
    function deposit() external payable;
}

interface IERC20Like6551 {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

interface IAavePool6551 {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode)
        external;
}

interface IDebtToken6551 {
    function approveDelegation(address delegatee, uint256 amount) external;
    function balanceOf(address account) external view returns (uint256);
    function borrowAllowance(address fromUser, address toUser)
        external
        view
        returns (uint256);
}

// Read-only Mainnet-fork proof of the full funnel:
// ERC-6551 account collateral -> delegation -> delegatee borrow -> USDC receipt
// -> repayment of the delegator's debt; plus negative cases. Runs only when
// FORK_RPC_URL is set; no deployment and no real transaction.
contract EWBDrawdownDelegateeForkTest {
    VmFork private constant vm = VmFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant USDC_DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    uint256 private constant TOKEN_ID = 636;
    address private constant RECIPIENT = address(0xCAFE);

    function _fork() private {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
    }

    function _setupAccountWithWeth(uint256 ethAmount)
        private
        returns (address account, address holder)
    {
        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        account = IRegistry6551(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, NFT, TOKEN_ID
        );
        holder = IERC721Owner6551(NFT).ownerOf(TOKEN_ID);
        require(holder != address(0), "token 636 has no holder on the fork");
        require(account.code.length != 0, "account has no code on the fork");

        vm.deal(account, ethAmount + 1 ether);

        vm.prank(holder);
        EWBTokenBoundAccount(payable(account)).execute(
            WETH,
            ethAmount,
            abi.encodeWithSelector(IWeth6551.deposit.selector),
            0
        );
        vm.prank(holder);
        EWBTokenBoundAccount(payable(account)).execute(
            WETH,
            0,
            abi.encodeWithSelector(IERC20Like6551.approve.selector, POOL, ethAmount),
            0
        );
        vm.prank(holder);
        EWBTokenBoundAccount(payable(account)).execute(
            POOL,
            0,
            abi.encodeWithSelector(
                IAavePool6551.supply.selector, WETH, ethAmount, account, uint16(0)
            ),
            0
        );
    }

    function _approveDelegation(
        address account,
        address holder,
        address delegatee,
        uint256 amount
    ) private {
        vm.prank(holder);
        EWBTokenBoundAccount(payable(account)).execute(
            USDC_DEBT,
            0,
            abi.encodeWithSelector(
                IDebtToken6551.approveDelegation.selector, delegatee, amount
            ),
            0
        );
    }

    function testForkDelegateeBorrowAndRepay() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        _approveDelegation(account, holder, address(delegatee), 5_000e6);

        require(IDebtToken6551(USDC_DEBT).balanceOf(account) == 0, "debt before is not zero");
        uint256 allowanceBefore =
            IDebtToken6551(USDC_DEBT).borrowAllowance(account, address(delegatee));
        require(allowanceBefore >= 100e6, "delegation not recorded");
        delegatee.borrowFor(account, 100e6);
        uint256 allowanceAfter =
            IDebtToken6551(USDC_DEBT).borrowAllowance(account, address(delegatee));
        require(allowanceAfter < allowanceBefore, "delegation allowance not consumed");
        require(allowanceAfter + 100e6 + 2 >= allowanceBefore, "delegation consumed too much");

        require(
            IERC20Like6551(USDC).balanceOf(address(delegatee)) == 100e6,
            "delegatee did not receive the USDC"
        );
        uint256 debtAfterBorrow = IDebtToken6551(USDC_DEBT).balanceOf(account);
        require(
            debtAfterBorrow > 0 && debtAfterBorrow <= 100e6 + 2,
            "debt was not booked on the delegator"
        );
        require(delegatee.outstanding(account) == 100e6, "outstanding not tracked");

        delegatee.repayFor(account, 100e6);

        // Aave leaves a few wei of rounding dust after an exact repayment.
        require(
            IDebtToken6551(USDC_DEBT).balanceOf(account) <= 10,
            "delegator debt was not repaid"
        );
        require(delegatee.outstanding(account) == 0, "outstanding not cleared");
        require(
            IERC20Like6551(USDC).balanceOf(address(delegatee)) <= 1,
            "delegatee USDC not spent on repayment"
        );
    }

    function testForkDelegateeBorrowRevertsWithoutAllowance() public {
        _fork();
        if (block.chainid != 1) return;

        (address account,) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);

        vm.expectPartialRevert(EWBDrawdownDelegatee.DelegationMissing.selector);
        delegatee.borrowFor(account, 100e6);
        require(IDebtToken6551(USDC_DEBT).balanceOf(account) == 0, "debt booked without allowance");
    }

    function testForkDelegateeBorrowRevertsWithoutCollateral() public {
        _fork();
        if (block.chainid != 1) return;

        address other = address(0xBEEF);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);

        vm.prank(other);
        IDebtToken6551(USDC_DEBT).approveDelegation(address(delegatee), 100e6);

        vm.expectRevert(EWBDrawdownDelegatee.NoCollateral.selector);
        delegatee.borrowFor(other, 100e6);
        require(IDebtToken6551(USDC_DEBT).balanceOf(other) == 0, "debt booked with no collateral");
    }

    function testForkDelegateeFullBorrowForwardRepayCycle() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        _approveDelegation(account, holder, address(delegatee), 5_000e6);

        delegatee.borrowFor(account, 5_000e6);
        require(delegatee.totalOutstanding() == 5_000e6, "principal not tracked");

        // Default reserve is zero: the borrowed principal reaches the recipient.
        require(IERC20Like6551(USDC).balanceOf(address(delegatee)) == 5_000e6, "borrow not received");
        uint256 recipientBefore = IERC20Like6551(USDC).balanceOf(RECIPIENT);
        delegatee.forwardUSDC(5_000e6);
        require(
            IERC20Like6551(USDC).balanceOf(RECIPIENT) == recipientBefore + 5_000e6,
            "recipient not paid"
        );

        // With the USDC forwarded, repayment needs separate funding first.
        vm.expectPartialRevert(EWBDrawdownDelegatee.InsufficientUSDC.selector);
        delegatee.repayFor(account, 5_000e6);

        address aUsdc = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
        vm.prank(aUsdc);
        IERC20Like6551(USDC).transfer(address(delegatee), 5_000e6);

        delegatee.repayFor(account, 5_000e6);
        require(IDebtToken6551(USDC_DEBT).balanceOf(account) <= 10, "debt not repaid");
        require(delegatee.totalOutstanding() == 0, "principal not cleared");
    }

    function testForkDelegateeReserveHoldsPrincipal() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        _approveDelegation(account, holder, address(delegatee), 5_000e6);
        delegatee.setRepaymentReserve(100e6);

        delegatee.borrowFor(account, 100e6);
        // All 100 USDC is reserved at the delegatee; nothing is free to forward.
        vm.expectPartialRevert(EWBDrawdownDelegatee.ForwardExceedsFree.selector);
        delegatee.forwardUSDC(1e6);

        // Separate repayment funding frees the borrowed amount for forwarding.
        address aUsdc = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
        vm.prank(aUsdc);
        IERC20Like6551(USDC).transfer(address(delegatee), 100e6);

        uint256 recipientBefore = IERC20Like6551(USDC).balanceOf(RECIPIENT);
        delegatee.forwardUSDC(100e6);
        require(
            IERC20Like6551(USDC).balanceOf(RECIPIENT) == recipientBefore + 100e6,
            "recipient not paid"
        );
        require(IERC20Like6551(USDC).balanceOf(address(delegatee)) == 100e6, "reserve spent");

        delegatee.repayFor(account, 100e6);
        require(IDebtToken6551(USDC_DEBT).balanceOf(account) <= 10, "debt not repaid");
        require(delegatee.totalOutstanding() == 0, "principal not cleared");
    }

    function testForkDelegateePartialRepaymentIsAccounted() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        _approveDelegation(account, holder, address(delegatee), 5_000e6);
        delegatee.borrowFor(account, 100e6);

        delegatee.repayFor(account, 40e6);
        require(delegatee.outstanding(account) == 60e6, "partial principal not tracked");
        uint256 residualDebt = IDebtToken6551(USDC_DEBT).balanceOf(account);
        require(residualDebt > 0, "partial repayment cleared debt");

        // Fund any rounding/interest dust above the remaining balance, then
        // pass more than the actual debt; repayFor caps at the actual debt.
        uint256 balance = IERC20Like6551(USDC).balanceOf(address(delegatee));
        if (residualDebt > balance) {
            address aUsdc = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
            vm.prank(aUsdc);
            IERC20Like6551(USDC).transfer(address(delegatee), residualDebt - balance);
        }
        delegatee.repayFor(account, 100e6);
        require(delegatee.outstanding(account) == 0, "remaining principal not cleared");
        require(IDebtToken6551(USDC_DEBT).balanceOf(account) <= 10, "residual debt remains");
    }

    function testForkDelegateeOnlyOwner() public {
        _fork();
        if (block.chainid != 1) return;

        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        address other = address(0xBAD);

        vm.expectRevert(EWBDrawdownDelegatee.NotOwner.selector);
        vm.prank(other);
        delegatee.borrowFor(address(0xBEEF), 100e6);

        vm.expectRevert(EWBDrawdownDelegatee.NotOwner.selector);
        vm.prank(other);
        delegatee.repayFor(address(0xBEEF), 100e6);

        vm.expectRevert(EWBDrawdownDelegatee.NotOwner.selector);
        vm.prank(other);
        delegatee.forwardUSDC(1e6);

        vm.expectRevert(EWBDrawdownDelegatee.NotOwner.selector);
        vm.prank(other);
        delegatee.setRecipient(other);

        vm.expectRevert(EWBDrawdownDelegatee.NotOwner.selector);
        vm.prank(other);
        delegatee.setBorrowCap(1);
    }

    function testForkDelegateeEmergencyCapStopsNewBorrows() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        _approveDelegation(account, holder, address(delegatee), 5_000e6);
        delegatee.borrowFor(account, 100e6);

        delegatee.setBorrowCap(1);
        vm.expectPartialRevert(EWBDrawdownDelegatee.BorrowCapExceeded.selector);
        delegatee.borrowFor(account, 1e6);
    }

    function testForkDelegateeBorrowRevertsAboveCap() public {
        _fork();
        if (block.chainid != 1) return;

        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        vm.expectPartialRevert(EWBDrawdownDelegatee.BorrowCapExceeded.selector);
        delegatee.borrowFor(address(0xBEEF), 20_000e6 + 1);
    }

    function testCapCeilingIsTwentyThousandAndOwnerCannotRaiseIt() public {
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        require(delegatee.borrowCap() == 20_000e6, "default cap is not 20,000 USDC");
        require(
            delegatee.MAX_AGGREGATE_OUTSTANDING_USDC() == 20_000e6,
            "aggregate ceiling is not 20,000 USDC"
        );

        delegatee.setBorrowCap(20_000e6);
        require(delegatee.borrowCap() == 20_000e6, "ceiling not settable");
        delegatee.setBorrowCap(15_000e6);
        require(delegatee.borrowCap() == 15_000e6, "cap not lowerable");

        vm.expectPartialRevert(EWBDrawdownDelegatee.BorrowCapAboveMaximum.selector);
        delegatee.setBorrowCap(20_000e6 + 1);
        vm.expectRevert(EWBDrawdownDelegatee.ZeroAmount.selector);
        delegatee.setBorrowCap(0);
    }

    function testForkRepeatedBorrowingCannotExceedAggregateCap() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(40 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        _approveDelegation(account, holder, address(delegatee), type(uint256).max);

        delegatee.borrowFor(account, 10_000e6);
        require(delegatee.outstanding(account) == 10_000e6, "first principal mismatch");
        require(delegatee.totalOutstanding() == 10_000e6, "first aggregate mismatch");

        delegatee.borrowFor(account, 10_000e6);
        require(delegatee.outstanding(account) == 20_000e6, "second principal mismatch");
        require(delegatee.totalOutstanding() == 20_000e6, "second aggregate mismatch");

        vm.expectPartialRevert(EWBDrawdownDelegatee.BorrowCapExceeded.selector);
        delegatee.borrowFor(account, 1);
        require(delegatee.totalOutstanding() == 20_000e6, "cap bypassed by repeated borrowing");

        // Repaying principal restores only the repaid amount of capacity.
        address aUsdc = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
        vm.prank(aUsdc);
        IERC20Like6551(USDC).transfer(address(delegatee), 5_000e6);
        delegatee.repayFor(account, 5_000e6);
        require(delegatee.outstanding(account) == 15_000e6, "repaid principal not reduced");
        require(delegatee.totalOutstanding() == 15_000e6, "aggregate not reduced by repayment");

        delegatee.borrowFor(account, 5_000e6);
        require(delegatee.totalOutstanding() == 20_000e6, "repaid capacity not restored");
        vm.expectPartialRevert(EWBDrawdownDelegatee.BorrowCapExceeded.selector);
        delegatee.borrowFor(account, 1);
    }

    function testForkDelegateeBorrowRevertsBelowHealthFloor() public {
        _fork();
        if (block.chainid != 1) return;

        (address account, address holder) = _setupAccountWithWeth(10 ether);
        EWBDrawdownDelegatee delegatee = new EWBDrawdownDelegatee(address(this), RECIPIENT);
        delegatee.setBorrowCap(20_000e6);
        _approveDelegation(account, holder, address(delegatee), type(uint256).max);

        (, , uint256 availableBorrowsBase, , ,) = delegatee.position(account);
        uint256 maxUsdc = availableBorrowsBase / 1e2;
        require(maxUsdc > 0, "no available borrows on the fork");
        uint256 amount = (maxUsdc * 80) / 100;
        require(amount > 0, "amount is zero");

        vm.expectPartialRevert(EWBDrawdownDelegatee.HealthFactorTooLow.selector);
        delegatee.borrowFor(account, amount);
        require(IDebtToken6551(USDC_DEBT).balanceOf(account) == 0, "debt booked below health floor");
    }
}
