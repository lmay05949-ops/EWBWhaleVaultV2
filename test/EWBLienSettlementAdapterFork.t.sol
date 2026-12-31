// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBLienSettlementAdapter as Adapter} from "../contracts/EWBLienSettlementAdapter.sol";

interface VmAdapterFork {
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function prank(address sender) external;
    function deal(address account, uint256 newBalance) external;
    function warp(uint256 timestamp) external;
    function mockCall(address where, bytes calldata data, bytes calldata returnData) external;
}

interface IAdapterForkToken {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
    function deposit() external payable;
}

interface IAdapterForkPool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
}

interface IAdapterForkDebt {
    function approveDelegation(address delegatee, uint256 amount) external;
    function balanceOf(address account) external view returns (uint256);
}

contract EWBLienSettlementAdapterForkTest {
    VmAdapterFork private constant vm = VmAdapterFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant WETH_DEBT = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    bytes32 private constant DEED = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    Adapter private adapter;

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function _setUpAdapter() private returns (uint256 expiry) {
        adapter = new Adapter(address(this));
        vm.prank(OWNER);
        adapter.bindDeed(DEED, block.timestamp + 730 days);
        expiry = block.timestamp + 730 days;
        vm.deal(address(this), 30 ether);
        IAdapterForkToken(WETH).deposit{value: 30 ether}();
        IAdapterForkToken(WETH).approve(POOL, 30 ether);
        IAdapterForkPool(POOL).supply(WETH, 30 ether, address(this), 0);
        IAdapterForkDebt(WETH_DEBT).approveDelegation(address(adapter), 20 ether);
    }

    function testForkAdapterDrawUsdcSettlesToBallet() public {
        if (!_fork()) return;
        _setUpAdapter();
        uint256 beforeUsdc = IAdapterForkToken(USDC).balanceOf(OWNER);
        vm.prank(OWNER);
        adapter.drawUSDC(5 ether, 1_000e6, block.timestamp + 300);
        require(IAdapterForkToken(USDC).balanceOf(OWNER) >= beforeUsdc + 1_000e6, "USDC settlement");
        require(adapter.drawnWeth() == 5 ether && adapter.debtWeth() >= 5 ether - 2, "debt accounting");
        require(adapter.remainingCap() <= 15 ether, "20 WETH cap");
    }

    function testForkAdapterAtomicRollbackOnSlippageAndDeadline() public {
        if (!_fork()) return;
        _setUpAdapter();
        uint256 beforeUsdc = IAdapterForkToken(USDC).balanceOf(OWNER);
        bytes memory slip = abi.encodeCall(Adapter.drawUSDC, (5 ether, 1e30, block.timestamp + 300));
        vm.prank(OWNER);
        (bool ok,) = address(adapter).call(slip);
        require(!ok && adapter.drawnWeth() == 0 && IAdapterForkDebt(WETH_DEBT).balanceOf(address(this)) == 0, "slip");
        bytes memory late = abi.encodeCall(Adapter.drawUSDC, (5 ether, 1_000e6, block.timestamp - 1));
        vm.prank(OWNER);
        (ok,) = address(adapter).call(late);
        require(!ok, "deadline");
        require(IAdapterForkToken(USDC).balanceOf(OWNER) == beforeUsdc, "no USDC movement");
    }

    function testForkAdapterMintedRightBlocksDrawButNotMaturedRelease() public {
        if (!_fork()) return;
        uint256 expiry = _setUpAdapter();
        require(adapter.enforced(block.timestamp), "deed enforced");
        // Simulated status change: #761 becomes minted. Status check only, not
        // an on-chain power over the collection's open mint.
        vm.mockCall(
            0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4,
            abi.encodeWithSelector(0x6352211e, 761),
            abi.encode(address(this))
        );
        (bool m761, bool m871) = adapter.rightsUnminted();
        require(!m761 && m871 && !adapter.enforced(block.timestamp), "minted status");
        bytes memory draw = abi.encodeCall(Adapter.drawUSDC, (5 ether, 1_000e6, block.timestamp + 300));
        vm.prank(OWNER);
        (bool ok,) = address(adapter).call(draw);
        require(!ok, "draw blocked while minted");
        require(adapter.drawnWeth() == 0 && IAdapterForkDebt(WETH_DEBT).balanceOf(address(this)) == 0, "no debt");
        vm.warp(expiry);
        vm.prank(OWNER);
        adapter.release();
        require(!adapter.locked(), "matured release still allowed");
    }

    function testForkAdapterRepayThenReleaseAtMaturity() public {
        if (!_fork()) return;
        uint256 expiry = _setUpAdapter();
        vm.prank(OWNER);
        adapter.drawUSDC(5 ether, 1_000e6, block.timestamp + 300);
        vm.warp(expiry);
        vm.prank(OWNER);
        (bool ok,) = address(adapter).call(abi.encodeCall(Adapter.release, ()));
        require(!ok, "release blocked by debt");
        uint256 debt = IAdapterForkDebt(WETH_DEBT).balanceOf(address(this));
        vm.deal(address(this), debt + 2 ether);
        IAdapterForkToken(WETH).deposit{value: debt + 1}();
        IAdapterForkToken(WETH).transfer(address(adapter), debt + 1);
        vm.prank(OWNER);
        adapter.repayWETH(debt + 1);
        vm.prank(OWNER);
        adapter.release();
        require(!adapter.locked(), "released after repayment");
    }
}
