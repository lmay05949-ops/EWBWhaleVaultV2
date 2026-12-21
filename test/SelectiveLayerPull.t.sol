// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/AtomicErc6551Token.sol";
import "../contracts/SelectiveLayerPull.sol";

interface VmForkSelective {
    function prank(address sender) external;
    function expectRevert() external;
    function expectRevert(bytes4 selector) external;
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
}

interface IVaultSelectiveView {
    function lockCount() external view returns (uint256);
    function tiersLocked() external view returns (bool);
    function oracle() external view returns (address);
}

interface IOracleFloorView {
    function getFloorPriceETH() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
}

/// @dev Mainnet-fork proof of the selective layer. No mock, no harness and no
///      local stand-in: every address is a real mainnet contract and every
///      value is a real read at the pinned block; the only local deployments
///      are the two containers under test, `AtomicErc6551Token` and
///      `SelectiveLayerPull`, from their own sources.
///
///      It runs only when FORK_RPC_URL is set (FORK_BLOCK_NUMBER pins the
///      block). It signs nothing, broadcasts nothing, mints nothing, opens no
///      WETH debt and moves no USDC: USDC only, no Weth, Aave out.
///
///      What it can prove today, and what it cannot: the real verified vault
///      `0x7048…b07529` records `lockCount()` 0 and `tiersLocked()` true, so
///      no confirmed lock exists there yet — a pull is refused and no slice
///      moves. The cherry-pick of a confirmed lock is proven once a fresh
///      token is minted and locked by its owner (`lockMintingRights`); that
///      needs the owner's signature and is not done here.
contract SelectiveLayerPullForkTest {
    VmForkSelective private constant vm =
        VmForkSelective(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;

    /// @notice The verified vault and the deployed single-floor oracle it
    ///         points at (read from the vault's own `oracle()`, asserted
    ///         below — not assumed).
    address private constant VERIFIED_VAULT =
        0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529;

    uint256 private constant ONE_UNIT = 1e12; // 1 unit = 1 USDC (6 -> 18 decimals)

    function _fork() private {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
    }

    /// @dev The atomic token is deployed into the fork VM only, by the owner,
    ///      its backing address being the owner wallet (a real USDC read at
    ///      the fork block), and the layer is pointed at the real verified
    ///      vault and at the oracle the vault itself names.
    function _deploy()
        private
        returns (AtomicErc6551Token token, SelectiveLayerPull layer, address oracle)
    {
        oracle = IVaultSelectiveView(VERIFIED_VAULT).oracle();
        require(oracle != address(0) && oracle.code.length != 0, "no oracle on the vault");

        vm.prank(OWNER);
        token = new AtomicErc6551Token("EWB Atomic 6551", "EWBA6551", OWNER);

        // The caps are read before the prank: the staticcalls would otherwise
        // consume it and the layer's constructor would see the test contract.
        uint256 perCall = token.totalSupply() / 4;
        uint256 perLock = token.totalSupply() / 2;

        vm.prank(OWNER);
        layer = new SelectiveLayerPull(
            address(token),
            VERIFIED_VAULT,
            oracle,
            address(0), // bridge not wired in this proof; no bridge read is claimed
            address(0), // no escrow leg wired here; no escrow read is claimed
            perCall,
            perLock
        );
    }

    function testForkReadsTheRealVaultAndOracle() public {
        _fork();
        if (block.chainid != 1) return;
        (AtomicErc6551Token token, SelectiveLayerPull layer, address oracle) = _deploy();

        require(token.USDC() == USDC, "the token's USDC is not the recorded one");
        require(token.backingAddress() == OWNER, "backing is not the owner wallet");
        require(
            IERC20Selective(USDC).balanceOf(OWNER) > 0,
            "the owner wallet holds no USDC at this fork block"
        );

        require(layer.vault() == VERIFIED_VAULT, "layer vault is wrong");
        require(layer.oracle() == oracle, "layer oracle is wrong");
        require(layer.bridge() == address(0), "bridge should be unset here");
        require(layer.token() == address(token), "layer token is wrong");

        // The vault's own state, as read: no lock is recorded there.
        require(
            IVaultSelectiveView(VERIFIED_VAULT).lockCount() == 0,
            "the verified vault now records a lock; this proof reads lockCount 0"
        );
        require(IVaultSelectiveView(VERIFIED_VAULT).tiersLocked(), "tiers are not locked");

        // The oracle is the real single-floor oracle: its floor is a real read
        // (it reverts when stale, which is why the fresh tiered oracle exists).
        try IOracleFloorView(oracle).getFloorPriceETH() returns (uint256 floorETH) {
            require(floorETH > 0, "oracle floor read zero");
        } catch {
            // Unavailable at this block is allowed and is not read as zero.
        }

        // No lock may be pulled before one is confirmed: nothing is reserved,
        // so no tranche opens and no slice moves.
        require(!layer.lockConfirmed(0), "lock 0 reads confirmed");
        vm.prank(OWNER);
        vm.expectRevert();
        layer.pull(1, ONE_UNIT);

        require(layer.trancheCount() == 0, "a tranche opened on an unconfirmed pull");
        require(layer.pulledUnits(1) == 0, "a slice was recorded");
        require(token.balanceOf(address(layer)) == 0, "tokens were moved in");
    }

    function testForkPegIsTheLiveUsdcRead() public {
        _fork();
        if (block.chainid != 1) return;
        (AtomicErc6551Token token, SelectiveLayerPull layer,) = _deploy();

        uint256 usdcAtBacking = IERC20Selective(USDC).balanceOf(OWNER);
        require(
            layer.peggedCeilingUnits() == usdcAtBacking * ONE_UNIT,
            "ceiling is not USDC at 1 unit = 1 USDC"
        );
        require(
            layer.peggedCeilingUnits() == token.totalSupply(),
            "the supply is not the live USDC read"
        );
        require(layer.isPegged(), "the dollar peg does not read as holding");
        require(IERC20Selective(USDC).decimals() == 6, "USDC decimals are not 6");
    }

    function testForkOwnerOnlyAndNoTrancheWithoutLock() public {
        _fork();
        if (block.chainid != 1) return;
        (, SelectiveLayerPull layer,) = _deploy();

        vm.prank(address(0xBEEF));
        vm.expectRevert(SelectiveLayerPull.NotOwner.selector);
        layer.pull(1, ONE_UNIT);

        require(COLLECTION.code.length > 0, "the collection has no code here");
        require(layer.trancheCount() == 0, "a tranche opened");
    }
}
