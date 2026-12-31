// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedRightsVault as Vault} from "../contracts/EWBUnmintedRightsVault.sol";
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";
import {EWBAaveDrawdownBridge as Bridge} from "../contracts/EWBAaveDrawdownBridge.sol";

interface VmUsdcFork {
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function prank(address sender) external;
    function deal(address account, uint256 newBalance) external;
}

interface IUsdcForkRegistry {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

interface IUsdcForkToken {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function deposit() external payable;
}

interface IUsdcForkPool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function getUserAccountData(address user)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

interface IUsdcForkDebt {
    function approveDelegation(address delegatee, uint256 amount) external;
    function balanceOf(address account) external view returns (uint256);
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
}

/// @notice Live Mainnet fork proof for EWBAaveDrawdownBridge.drawUSDC: atomic
///         Aave WETH borrow, fixed-router WETH->USDC swap, minimum output,
///         deadline, restricted routing, authority debt reconciliation and
///         USDC settlement exclusively to Ballet, plus atomic rollback checks.
contract EWBAaveDrawdownBridgeUsdcForkTest {
    VmUsdcFork private constant vm = VmUsdcFork(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant WETH_DEBT = 0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE;
    address private constant AWETH = 0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8;
    bytes32 private constant DEED = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    string private constant PURPOSE =
        "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days";

    Vault private vault;
    Authority private authority;
    Bridge private bridge;
    address private impl;

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function ids() private pure returns (uint256[] memory out) {
        out = new uint256[](2);
        out[0] = 761;
        out[1] = 871;
    }

    function _setUpBridge(uint256 collateralWei) private {
        impl = address(new TBA());
        vault = new Vault(ORACLE);
        authority = new Authority(impl, address(vault));
        address account761;
        address account871;
        vm.prank(OWNER);
        account761 = IUsdcForkRegistry(REGISTRY).createAccount(impl, bytes32(0), 1, NFT, 761);
        vm.prank(OWNER);
        account871 = IUsdcForkRegistry(REGISTRY).createAccount(impl, bytes32(0), 1, NFT, 871);
        vm.prank(OWNER);
        authority.setImplementationApproval(impl, true);
        vm.prank(OWNER);
        authority.setAuthority(761);
        vm.prank(OWNER);
        authority.setAuthority(871);
        vm.prank(OWNER);
        TBA(payable(account761)).configureDeedRole(address(authority), OWNER);
        vm.prank(OWNER);
        TBA(payable(account871)).configureDeedRole(address(authority), OWNER);
        vm.prank(OWNER);
        vault.setDeedAuthority(address(authority));
        vm.prank(OWNER);
        vault.lockDeedRights(ids(), PURPOSE, block.timestamp + 730 days);
        vm.prank(OWNER);
        authority.approveDeedByController(DEED, 761);
        vm.prank(OWNER);
        authority.approveDeedByController(DEED, 871);
        bridge = new Bridge(address(this), impl, address(authority));
        vm.prank(OWNER);
        authority.setRecorder(address(bridge));
        vm.prank(OWNER);
        authority.bindLock(1, DEED);

        vm.deal(address(this), collateralWei);
        IUsdcForkToken(WETH).deposit{value: collateralWei}();
        IUsdcForkToken(WETH).approve(POOL, collateralWei);
        IUsdcForkPool(POOL).supply(WETH, collateralWei, address(this), 0);
        IUsdcForkDebt(WETH_DEBT).approveDelegation(address(bridge), 20 ether);
    }

    function testForkDrawUsdcSettlesToBallet() public {
        if (!_fork()) return;
        _setUpBridge(30 ether);
        uint256 balletUsdcBefore = IUsdcForkToken(USDC).balanceOf(OWNER);
        uint256 deadline = block.timestamp + 300;
        vm.prank(OWNER);
        bridge.drawUSDC(5 ether, 1_000e6, deadline);
        uint256 balletUsdcAfter = IUsdcForkToken(USDC).balanceOf(OWNER);
        require(balletUsdcAfter >= balletUsdcBefore + 1_000e6, "Ballet USDC settlement");
        require(bridge.drawnWeth() == 5 ether, "bridge drawn");
        require(authority.drawnWeth() == 5 ether, "authority drawn");
        require(IUsdcForkDebt(WETH_DEBT).balanceOf(address(this)) >= 5 ether - 2, "Aave debt recorded");
        require(IUsdcForkDebt(WETH_DEBT).borrowAllowance(address(this), address(bridge)) <= 15 ether, "delegation used");
        (,,,,, uint256 hf) = IUsdcForkPool(POOL).getUserAccountData(address(this));
        require(hf >= 2e18, "health factor after draw");
        require(authority.enforced(block.timestamp), "deed still enforced");
        require(bridge.availableCredit() <= 15 ether, "remaining capacity");
    }

    function testForkDrawUsdcRevertsAtomicallyOnSlippage() public {
        if (!_fork()) return;
        _setUpBridge(30 ether);
        uint256 balletUsdcBefore = IUsdcForkToken(USDC).balanceOf(OWNER);
        uint256 collateralBefore = IUsdcForkToken(AWETH).balanceOf(address(this));
        bytes memory callData = abi.encodeCall(Bridge.drawUSDC, (5 ether, 1e30, block.timestamp + 300));
        vm.prank(OWNER);
        (bool ok,) = address(bridge).call(callData);
        require(!ok, "slippage must revert");
        require(IUsdcForkToken(USDC).balanceOf(OWNER) == balletUsdcBefore, "USDC unchanged");
        require(bridge.drawnWeth() == 0 && authority.drawnWeth() == 0, "draw rolled back");
        require(IUsdcForkDebt(WETH_DEBT).balanceOf(address(this)) == 0, "Aave debt rolled back");
        require(IUsdcForkToken(AWETH).balanceOf(address(this)) == collateralBefore, "collateral unchanged");
    }

    function testForkDrawUsdcRevertsAtomicallyOnExpiredDeadline() public {
        if (!_fork()) return;
        _setUpBridge(30 ether);
        bytes memory callData = abi.encodeCall(Bridge.drawUSDC, (5 ether, 1_000e6, block.timestamp - 1));
        vm.prank(OWNER);
        (bool ok,) = address(bridge).call(callData);
        require(!ok, "expired deadline must revert");
        require(bridge.drawnWeth() == 0 && IUsdcForkDebt(WETH_DEBT).balanceOf(address(this)) == 0, "no state");
    }

    function testForkDrawUsdcRestrictsCallerAndOversizedDraw() public {
        if (!_fork()) return;
        _setUpBridge(30 ether);
        bytes memory callData = abi.encodeCall(Bridge.drawUSDC, (5 ether, 1_000e6, block.timestamp + 300));
        (bool ok,) = address(bridge).call(callData);
        require(!ok, "non-owner must revert");
        bytes memory over = abi.encodeCall(Bridge.drawUSDC, (21 ether, 1_000e6, block.timestamp + 300));
        vm.prank(OWNER);
        (ok,) = address(bridge).call(over);
        require(!ok, "over delegation/cap must revert");
        bytes memory zero = abi.encodeCall(Bridge.drawUSDC, (0, 1_000e6, block.timestamp + 300));
        vm.prank(OWNER);
        (ok,) = address(bridge).call(zero);
        require(!ok, "zero amount must revert");
        require(bridge.drawnWeth() == 0 && IUsdcForkDebt(WETH_DEBT).balanceOf(address(this)) == 0, "no state");
    }
}
