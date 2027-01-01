// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../deed-credit-handshake/contracts/EWBAaveWethDelegation.sol";

interface VmDelegation {
    function prank(address sender) external;
}

contract MockWethD {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 amount) external { balanceOf[to] += amount; }
    function move(address from, address to, uint256 amount) external {
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
    }
    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract MockDebtD {
    mapping(address => mapping(address => uint256)) public borrowAllowance;
    function set(address from, address to, uint256 amount) external { borrowAllowance[from][to] = amount; }
}

contract MockPriceD {
    uint256 public price = 2000e8;
    function getAssetPrice(address) external view returns (uint256) { return price; }
}

contract MockPoolD {
    MockWethD public weth;
    MockDebtD public debt;
    address public aWeth;
    uint256 public hf = 2e18;
    uint256 public hfAfter = 2e18;
    uint256 public collateral = 100_000e8;
    uint256 public debtBase = 0;
    uint256 public available = 1_000_000e8;
    constructor(MockWethD w_, MockDebtD d_, address a_) { weth = w_; debt = d_; aWeth = a_; }
    function setHf(uint256 hf_) external { hf = hf_; hfAfter = hf_; }
    function borrow(address, uint256 amount, uint256, uint16, address onBehalfOf) external {
        uint256 a = debt.borrowAllowance(onBehalfOf, msg.sender);
        require(a >= amount, "allowance");
        debt.set(onBehalfOf, msg.sender, a - amount);
        weth.move(aWeth, msg.sender, amount);
        hf = hfAfter;
    }
    function getUserAccountData(address) external view returns (uint256, uint256, uint256, uint256, uint256, uint256) {
        return (collateral, debtBase, available, 8400, 8400, hf);
    }
}

contract MockVaultD {
    uint256 public face = 630 ether;
    bool public active = true;
    function setFace(uint256 f) external { face = f; }
    function getLock(uint256) external view returns (uint256[] memory, uint256, uint256, uint256, uint256, bool, string memory) {
        uint256[] memory ids = new uint256[](2);
        ids[0] = 636; ids[1] = 640;
        return (ids, face, 1_000_000e18, 1, 0, active, "EWB-V2-Epic-Collateral");
    }
}

contract MockNftD {
    address public holder = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    function ownerOf(uint256) external view returns (address) { return holder; }
}

contract EWBAaveWethDelegationTest {
    VmDelegation constant vm = VmDelegation(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant CREDITOR = address(0xC0FFEE);

    MockWethD weth;
    MockDebtD debt;
    MockPriceD price;
    MockPoolD pool;
    MockVaultD vault;
    MockNftD nft;
    EWBAaveWethDelegation h;

    function setUp() public {
        weth = new MockWethD();
        debt = new MockDebtD();
        price = new MockPriceD();
        address aWeth = address(0xA11CE);
        pool = new MockPoolD(weth, debt, aWeth);
        vault = new MockVaultD();
        nft = new MockNftD();
        h = new EWBAaveWethDelegation(address(weth), address(pool), address(debt), aWeth, address(price), address(vault), address(nft), CREDITOR);
        weth.mint(aWeth, 100 ether);
    }

    function _accept() internal {
        vm.prank(CREDITOR);
        h.acceptDeed(bytes32(uint256(7)));
    }

    function testDrawRequiresAcceptance() public {
        bool reverted;
        vm.prank(BALLET);
        try h.draw(1 ether) { } catch { reverted = true; }
        require(reverted, "draw before acceptance must revert");
    }

    function testOnlyCreditorAccepts() public {
        bool reverted;
        try h.acceptDeed(bytes32(uint256(1))) { } catch { reverted = true; }
        require(reverted, "non-creditor must not accept");
    }

    function testCreditorAcceptsAndBalletDraws() public {
        _accept();
        require(h.accepted(), "accepted");
        debt.set(CREDITOR, address(h), 5 ether);
        uint256 beforeBallet = weth.balanceOf(BALLET);
        vm.prank(BALLET);
        h.draw(2 ether);
        require(weth.balanceOf(BALLET) == beforeBallet + 2 ether, "Ballet forwarded");
        require(debt.borrowAllowance(CREDITOR, address(h)) == 3 ether, "allowance consumed");
        require(h.cumulativeDrawn() == 2 ether, "cumulative");
    }

    function testDrawRevertsWithoutDelegation() public {
        _accept();
        bool reverted;
        vm.prank(BALLET);
        try h.draw(1 ether) { } catch { reverted = true; }
        require(reverted, "no delegation must revert");
    }

    function testDrawRevertsOnLowHealthFactor() public {
        _accept();
        debt.set(CREDITOR, address(h), 5 ether);
        pool.setHf(1.4e18);
        bool reverted;
        vm.prank(BALLET);
        try h.draw(1 ether) { } catch { reverted = true; }
        require(reverted, "hf 1.4 must revert");
    }

    function testBadLockRevertsSecurity() public {
        vault.setFace(1 ether);
        bool reverted;
        vm.prank(CREDITOR);
        try h.acceptDeed(bytes32(uint256(7))) { } catch { reverted = true; }
        require(reverted, "wrong face must revert");
    }

    function testReadinessView() public {
        _accept();
        debt.set(CREDITOR, address(h), 5 ether);
        (bool ready, uint256 allowance, uint256 liquidity, uint256 hf,, bytes32 deed) = h.readiness();
        require(ready, "ready");
        require(allowance == 5 ether && liquidity == 100 ether && hf == 2e18 && deed == bytes32(uint256(7)), "reads");
    }
}
