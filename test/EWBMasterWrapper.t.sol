// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBMasterWrapper.sol";

interface VmMW { function prank(address sender) external; function startPrank(address sender) external; function stopPrank() external; }

contract MockUsdcMW {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function setAllowance(address owner, address spender, uint256 a) external { allowance[owner][spender] = a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) { balanceOf[msg.sender] -= a; balanceOf[to] += a; return true; }
    function transferFrom(address f, address t, uint256 a) external returns (bool) {
        require(allowance[f][msg.sender] >= a, "allow");
        allowance[f][msg.sender] -= a; balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}
contract MockDebtMW {
    mapping(address => uint256) public balanceOf;
    function set(address a, uint256 v) external { balanceOf[a] = v; }
}
contract MockOracleMW {
    uint256 public floor = 315 ether; uint256 public ethUsd = 1600e18;
    uint256 public manualFloorSetAt = block.timestamp; uint256 public manualFloorMaxAge = 7 days; bool public useManualFloor = true;
    function getFloorPriceETH() external view returns (uint256) { return floor; }
    function getETHUSDPrice() external view returns (uint256) { return ethUsd; }
    function setStale() external { manualFloorSetAt = 0; }
}
contract MockVaultMW {
    uint256 public face = 630 ether; bool public active = true;
    function getLock(uint256) external view returns (uint256[] memory, uint256, uint256, uint256, uint256, bool, string memory) {
        uint256[] memory ids = new uint256[](2); ids[0] = 636; ids[1] = 640;
        return (ids, face, 1_000_000e18, 1, 0, active, "EWB-V2-Epic-Collateral");
    }
}
contract MockNftMW { address public holder = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    function ownerOf(uint256) external view returns (address) { return holder; } }
contract MockPoolMW {
    MockUsdcMW usdc; MockDebtMW debt; uint256 public hf = 2e18; uint256 public hfAfter = 2e18;
    uint256 public collateral = 100_000e8; uint256 public debtBase = 0; uint256 public available = 1_000_000e6;
    constructor(MockUsdcMW u_, MockDebtMW d_) { usdc = u_; debt = d_; }
    function setHf(uint256 h) external { hf = h; hfAfter = h; }
    function borrow(address, uint256 amount, uint256, uint16, address onBehalfOf) external {
        usdc.transfer(msg.sender, amount);
        debt.set(onBehalfOf, debt.balanceOf(onBehalfOf) + amount);
        debtBase += amount; hf = hfAfter;
    }
    function repay(address, uint256 amount, uint256, address onBehalfOf) external returns (uint256) {
        usdc.transferFrom(msg.sender, address(this), amount);
        debt.set(onBehalfOf, debt.balanceOf(onBehalfOf) - amount);
        return amount;
    }
    function getUserAccountData(address) external view returns (uint256, uint256, uint256, uint256, uint256, uint256) {
        return (collateral, debtBase, available, 8400, 8400, hf);
    }
    function getConfiguration(address) external pure returns (uint256) { return 0; }
}

contract EWBMasterWrapperTest {
    VmMW constant vm = VmMW(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant CREDITOR = address(0xC0FFEE);
    MockUsdcMW usdc; MockDebtMW debt; MockOracleMW oracle; MockVaultMW vault; MockNftMW nft; MockPoolMW pool;
    EWBMasterWrapper w;

    function setUp() public {
        usdc = new MockUsdcMW(); debt = new MockDebtMW(); oracle = new MockOracleMW(); vault = new MockVaultMW(); nft = new MockNftMW();
        pool = new MockPoolMW(usdc, debt);
        usdc.mint(address(pool), 1_000_000e6);
        w = new EWBMasterWrapper(address(pool), address(debt), address(oracle), address(vault), address(nft), CREDITOR);
    }
    function _accept() internal { vm.prank(CREDITOR); w.acceptDeed(bytes32(uint256(9))); }

    function testBorrowRequiresAcceptance() public {
        bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "needs deed");
    }
    function testOnlyCreditorAccepts() public {
        bool r; try w.acceptDeed(bytes32(uint256(1))) { } catch { r = true; } require(r, "creditor only");
    }
    function testBorrowForwardsAndRepayPartialAndFull() public {
        _accept();
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        require(usdc.balanceOf(BALLET) == 10_000e6, "forwarded");
        require(w.outstanding() == 10_000e6 && !w.releaseAllowed(), "debt recorded");
        usdc.mint(BALLET, 10_000e6);
        usdc.setAllowance(BALLET, address(w), 10_000e6);
        vm.startPrank(BALLET);
        w.repay(4_000e6);
        require(w.outstanding() == 6_000e6 && !w.releaseAllowed(), "partial");
        w.repay(6_000e6);
        vm.stopPrank();
        require(w.outstanding() == 0 && w.releaseAllowed(), "full repay releases");
    }
    function testLowHfReverts() public {
        _accept(); pool.setHf(1.4e18); bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "hf floor");
    }
    function testStaleOracleReverts() public {
        _accept(); oracle.setStale(); bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "stale oracle");
    }
    function testReadiness() public {
        _accept();
        (bool ready, uint256 hf, uint256 floorETH, uint256 ethUsd,, bytes32 deed) = w.readiness();
        require(ready && hf == 2e18 && floorETH == 315 ether && ethUsd == 1600e18 && deed == bytes32(uint256(9)), "readiness");
    }
}
