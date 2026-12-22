// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "../contracts/EWBAaveAtomicDelegatee.sol";

interface VmAtomic {
    function envOr(string calldata, string calldata) external returns (string memory);
    function envOr(string calldata, uint256) external returns (uint256);
    function createSelectFork(string calldata) external returns (uint256);
    function createSelectFork(string calldata, uint256) external returns (uint256);
    function prank(address) external;
    function deal(address, uint256) external;
    function warp(uint256) external;
    function expectRevert() external;
}
interface IAtomicSupply {
    function supply(address,uint256,address,uint16) external;
}
interface IAtomicWeth { function deposit() external payable; }
interface IAtomicDelegation { function approveDelegation(address,uint256) external; }

// Fork-only exercise with synthetic test collateral. Never a live funding proof.
contract EWBAaveAtomicDelegateeForkTest {
    VmAtomic private constant vm = VmAtomic(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    address private constant HOLDER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    uint256 private constant ID = 6234;
    uint256 private constant AMOUNT = 10_000e6;
    event ForkUnavailable();

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) { emit ForkUnavailable(); return false; }
        uint256 bn = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (bn == 0) vm.createSelectFork(rpc);
        else vm.createSelectFork(rpc,bn);
        require(block.chainid == 1, "Not mainnet fork");
        return true;
    }

    function _setup(bool fund, bool delegate, bool lockNow) private
        returns (EWBAaveDebtLinkedLock lock, EWBAaveAtomicDelegatee d, address account) {
        lock = new EWBAaveDebtLinkedLock(HOLDER);
        require(IERC721OwnerLock(lock.COLLECTION()).ownerOf(ID) == HOLDER, "Candidate ownership changed");
        vm.prank(HOLDER);
        account = lock.createAccount(ID);
        vm.prank(HOLDER);
        d = new EWBAaveAtomicDelegatee(lock, ID);
        if (fund) {
            // Synthetic ETH ONLY at local fork; all Aave/token calls use live protocol bytecode.
            vm.deal(account, 50 ether);
            vm.prank(HOLDER);
            AaveDebtLinkedAccount(payable(account)).execute(WETH, 50 ether,
                abi.encodeWithSelector(IAtomicWeth.deposit.selector), 0);
            vm.prank(HOLDER);
            AaveDebtLinkedAccount(payable(account)).execute(WETH, 0,
                abi.encodeWithSelector(IDelegateeToken.approve.selector, d.POOL(), 50 ether), 0);
            vm.prank(HOLDER);
            AaveDebtLinkedAccount(payable(account)).execute(d.POOL(), 0,
                abi.encodeWithSelector(IAtomicSupply.supply.selector, WETH, 50 ether, account, uint16(0)), 0);
        }
        if (delegate) {
            vm.prank(HOLDER);
            AaveDebtLinkedAccount(payable(account)).execute(d.USDC_DEBT(), 0,
                abi.encodeWithSelector(IAtomicDelegation.approveDelegation.selector, address(d), AMOUNT), 0);
        }
        if (lockNow) { vm.prank(HOLDER); lock.lock(ID); }
    }

    function testForkAtomicExactPayoutAndDebtLock() public {
        if (!_fork()) return;
        (EWBAaveDebtLinkedLock lock, EWBAaveAtomicDelegatee d, address account) = _setup(true,true,true);
        IDelegateeToken usdc = IDelegateeToken(d.USDC());
        uint256 beforeBalance = usdc.balanceOf(HOLDER);
        vm.prank(HOLDER);
        d.borrowAndForward();
        require(usdc.balanceOf(HOLDER) == beforeBalance + AMOUNT, "Wrong wallet payout");
        require(usdc.balanceOf(address(d)) == 0, "Unexpected delegatee balance");
        require(d.totalOutstanding() > 0 && lock.debtOf(account) > 0, "No debt");
        require(d.drawn(), "Draw flag missing");
        vm.expectRevert();
        vm.prank(HOLDER);
        d.borrowAndForward();
        vm.warp(lock.expiresAt(account) + 1);
        vm.expectRevert();
        vm.prank(HOLDER);
        lock.release(ID);
        require(lock.locked(account), "Released with debt");
    }

    function testForkAtomicRefusesUnfunded() public {
        if (!_fork()) return;
        (, EWBAaveAtomicDelegatee d, address account) = _setup(false,true,true);
        vm.expectRevert();
        vm.prank(HOLDER);
        d.borrowAndForward();
        require(!d.drawn() && IDelegateeDebtToken(d.USDC_DEBT()).balanceOf(account) == 0, "Debt or draw after revert");
    }

    function testForkAtomicRefusesMissingDelegation() public {
        if (!_fork()) return;
        (, EWBAaveAtomicDelegatee d, ) = _setup(true,false,true);
        vm.expectRevert();
        vm.prank(HOLDER);
        d.borrowAndForward();
        require(!d.drawn(), "Draw after revert");
    }

    function testForkAtomicRefusesUnlocked() public {
        if (!_fork()) return;
        (, EWBAaveAtomicDelegatee d, ) = _setup(true,true,false);
        vm.expectRevert();
        vm.prank(HOLDER);
        d.borrowAndForward();
        require(!d.drawn(), "Draw after revert");
    }

    function testForkAtomicRefusesExcludedToken() public {
        if (!_fork()) return;
        EWBAaveDebtLinkedLock lock = new EWBAaveDebtLinkedLock(HOLDER);
        vm.expectRevert();
        vm.prank(HOLDER);
        lock.createAccount(636);
        vm.expectRevert();
        vm.prank(HOLDER);
        lock.createAccount(640);
    }
}
