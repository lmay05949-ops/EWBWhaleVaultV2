// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBWhaleVaultFresh.sol";
import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBTokenBoundAccount.sol";
import "../contracts/EWBCollectiveLockGate.sol";
import "../contracts/UsdcEscrowLeg.sol";

interface VmCollective {
    function chainId(uint256 chainId) external;
    function etch(address target, bytes calldata code) external;
    function prank(address sender) external;
    function expectRevert(bytes4 selector) external;
}

contract CollectiveTestFeed {
    function decimals() external pure returns (uint8) {
        return 8;
    }

    function latestRoundData()
        external
        view
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (1, 2000e8, block.timestamp, block.timestamp, 1);
    }
}

contract MockAtomicToken {
    address public immutable backingAddress;
    uint256 public totalSupply;

    constructor(address backingAddress_, uint256 supply_) {
        backingAddress = backingAddress_;
        totalSupply = supply_;
    }
}

contract CollectiveIntegrationTest {
    VmCollective private constant vm =
        VmCollective(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;

    /// The collective gate is connected to the original minting-rights vault
    /// (`EWBWhaleVaultFresh`) and reads the vault's existing fresh oracle. It
    /// must not deploy a second oracle using the oracle contract as the
    /// Chainlink feed (which has no decimals() and reverts the deploy).
    function testGateUsesTheMintingRightsVaultAndItsFreshOracle() public {
        vm.chainId(1);
        CollectiveTestFeed feed = new CollectiveTestFeed();
        vm.etch(FEED, address(feed).code);

        EWBFloorOracleFresh oracle = new EWBFloorOracleFresh(FEED);
        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        EWBWhaleVaultFresh vault =
            new EWBWhaleVaultFresh(address(oracle), address(implementation));
        EWBCollectiveLockGate gate = new EWBCollectiveLockGate(address(vault));

        address gateOracle = address(gate.oracle());
        require(gateOracle == address(oracle), "gate did not keep the vault oracle");
        require(EWBFloorOracleFresh(gateOracle).ethUsdFeed() == FEED, "gate oracle feed is wrong");
        require(address(gate.vault()) == address(vault), "gate does not read the fresh vault");
    }

    /// With the tier floors set and no collective lock recorded, the gate reads
    /// not confirmed rather than a lock: the vault's tokenIdToLockId is zero.
    function testGateReadsNoCollectiveLockAsNotConfirmed() public {
        vm.chainId(1);
        CollectiveTestFeed feed = new CollectiveTestFeed();
        vm.etch(FEED, address(feed).code);

        EWBFloorOracleFresh oracle = new EWBFloorOracleFresh(FEED);
        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        EWBWhaleVaultFresh vault =
            new EWBWhaleVaultFresh(address(oracle), address(implementation));
        EWBCollectiveLockGate gate = new EWBCollectiveLockGate(address(vault));

        vm.prank(OWNER);
        oracle.setTierFloor(0, 315 ether);
        vm.prank(OWNER);
        oracle.setTierFloor(1, 22 ether);
        require(oracle.getTierFloorETH(0) == 315 ether, "floor 0");
        require(oracle.getTierFloorETH(1) == 22 ether, "floor 1");
        require(!gate.confirmed(), "gate reads confirmed with no collective lock");
        require(vault.lockCount() == 0, "the fresh vault holds a lock");
    }

    /// The escrow accepts only a token whose own backingAddress points back at
    /// the escrow; the wrong link is refused and the right link is recorded.
    function testEscrowBackingTokenMustPointBack() public {
        UsdcEscrowLeg escrow = new UsdcEscrowLeg();
        MockAtomicToken wrong = new MockAtomicToken(address(0xBEEF), 1e18);

        vm.prank(OWNER);
        vm.expectRevert(UsdcEscrowLeg.InvalidAddress.selector);
        escrow.setBackingToken(address(wrong));

        MockAtomicToken token = new MockAtomicToken(address(escrow), 1e18);
        vm.prank(OWNER);
        escrow.setBackingToken(address(token));
        require(escrow.backingToken() == address(token), "escrow did not link the token");
        require(token.backingAddress() == address(escrow), "token does not point back");
    }
}
