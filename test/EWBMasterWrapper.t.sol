// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBMasterWrapper.sol";

interface VmMW { function prank(address sender) external; function startPrank(address sender) external; function stopPrank() external; }

contract TokenMW {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function setAllowance(address o, address s, uint256 a) external { allowance[o][s] = a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) { balanceOf[msg.sender] -= a; balanceOf[to] += a; return true; }
    function transferFrom(address f, address t, uint256 a) external returns (bool) {
        require(allowance[f][msg.sender] >= a, "allow");
        allowance[f][msg.sender] -= a; balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}
contract DebtMW {
    mapping(address => mapping(address => uint256)) public borrowAllowance;
    mapping(address => uint256) public balanceOf;
    address public POOL; address public UNDERLYING_ASSET_ADDRESS;
    constructor(address pool_, address asset_) { POOL = pool_; UNDERLYING_ASSET_ADDRESS = asset_; }
    function set(address from, address to, uint256 a) external { borrowAllowance[from][to] = a; }
    function spend(address from, address to, uint256 a) external { borrowAllowance[from][to] -= a; balanceOf[from] += a; }
    function burn(address from, uint256 a) external { balanceOf[from] -= a; }
    function addInterest(address user, uint256 a) external { balanceOf[user] += a; }
}
contract OracleMW {
    uint256 public floor = 315 ether; uint256 public ethUsd = 1600e18;
    uint256 public manualFloorSetAt = 1; uint256 public manualFloorMaxAge = 7 days; bool public useManualFloor = true;
    function getFloorPriceETH() external view returns (uint256) { return floor; }
    function getETHUSDPrice() external view returns (uint256) { return ethUsd; }
    function setStale() external { manualFloorSetAt = 0; }
}
contract VaultMW {
    function getLock(uint256) external pure returns (uint256[] memory, uint256, uint256, uint256, uint256, bool, string memory) {
        uint256[] memory ids = new uint256[](2); ids[0] = 636; ids[1] = 640;
        return (ids, 630 ether, 1_000_000e18, 1, 0, true, "EWB-V2-Epic-Collateral");
    }
}
contract NftMW { function ownerOf(uint256) external pure returns (address) { return 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf; } }
contract DeedAccountMW {
    address public owner = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public tokenId = 636;
    address public nft;
    constructor(address nft_) { nft = nft_; }
    function token() external view returns (uint256, address, uint256) { return (block.chainid, nft, tokenId); }
}
contract PoolMW {
    TokenMW usdc; TokenMW weth; DebtMW uDebt; DebtMW wDebt;
    uint256 public hf = 2e18; uint256 public collateral = 100_000e8; uint256 public debtBase = 0; uint256 public available = 1_000_000e8;
    constructor(TokenMW u_, TokenMW w_, DebtMW ud_, DebtMW wd_) { usdc = u_; weth = w_; uDebt = ud_; wDebt = wd_; }
    function setDebts(DebtMW ud_, DebtMW wd_) external { uDebt = ud_; wDebt = wd_; }
    function setHf(uint256 h) external { hf = h; }
    function borrow(address asset, uint256 amount, uint256, uint16, address onBehalfOf) external {
        if (asset == address(usdc)) { uDebt.spend(onBehalfOf, msg.sender, amount); usdc.transfer(msg.sender, amount); }
        else { wDebt.spend(onBehalfOf, msg.sender, amount); weth.transfer(msg.sender, amount); }
    }
    function repay(address asset, uint256 amount, uint256, address onBehalfOf) external returns (uint256) {
        DebtMW d = asset == address(usdc) ? uDebt : wDebt;
        uint256 debt = d.balanceOf(onBehalfOf);
        uint256 pay = amount > debt ? debt : amount;
        if (asset == address(usdc)) usdc.transferFrom(msg.sender, address(this), pay);
        else weth.transferFrom(msg.sender, address(this), pay);
        d.burn(onBehalfOf, pay);
        return pay;
    }
    function getUserAccountData(address) external view returns (uint256, uint256, uint256, uint256, uint256, uint256) {
        return (collateral, debtBase, available, 8400, 8400, hf);
    }
    function getConfiguration(address) external pure returns (uint256) { return (uint256(1) << 56) | (uint256(1) << 58); }
}

contract EWBMasterWrapperTest {
    VmMW constant vm = VmMW(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address constant CREDITOR = address(0xC0FFEE);

    TokenMW usdc; TokenMW weth; DebtMW uDebt; DebtMW wDebt;
    OracleMW oracle; VaultMW vault; NftMW nft; DeedAccountMW acct; PoolMW pool;
    EWBMasterWrapper w;

    function setUp() public {
        usdc = new TokenMW(); weth = new TokenMW();
        oracle = new OracleMW(); vault = new VaultMW(); nft = new NftMW(); acct = new DeedAccountMW(address(nft));
        pool = new PoolMW(usdc, weth, new DebtMW(address(0), address(0)), new DebtMW(address(0), address(0)));
        uDebt = new DebtMW(address(pool), address(usdc));
        wDebt = new DebtMW(address(pool), address(weth));
        pool.setDebts(uDebt, wDebt);
        usdc.mint(address(pool), 1_000_000e6);
        weth.mint(address(pool), 1_000 ether);
        w = new EWBMasterWrapper(address(pool), address(usdc), address(uDebt), address(weth), address(wDebt), address(oracle), address(vault), address(nft), address(acct), CREDITOR);
    }
    function _root() internal pure returns (bytes32, bytes32) {
        bytes32 leafA = keccak256(abi.encodePacked(uint256(636)));
        bytes32 leafB = keccak256(abi.encodePacked(uint256(640)));
        bytes32 root = leafA <= leafB ? keccak256(abi.encodePacked(leafA, leafB)) : keccak256(abi.encodePacked(leafB, leafA));
        return (root, leafB);
    }
    function _accept() internal { (bytes32 root, ) = _root(); vm.prank(CREDITOR); w.acceptDeed(bytes32(uint256(9)), root); }

    function testBorrowRequiresAcceptance() public {
        uDebt.set(BALLET, address(w), 10_000e6);
        bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "needs deed");
    }
    function testOnlyCreditorAccepts() public {
        (bytes32 root, ) = _root(); bool r; try w.acceptDeed(bytes32(uint256(1)), root) { } catch { r = true; } require(r, "creditor only");
    }
    function testMerkleProof() public {
        _accept(); (, bytes32 leafB) = _root();
        bytes32[] memory proof = new bytes32[](1); proof[0] = leafB;
        require(w.verifyRight(636, proof), "member");
        require(!w.verifyRight(999, new bytes32[](0)), "not member");
    }
    function testBorrowWithoutDelegationReverts() public {
        _accept(); bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "needs delegation");
    }
    function testUsdcBorrowPartialFullRepayRelease() public {
        _accept();
        uDebt.set(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        require(usdc.balanceOf(BALLET) == 10_000e6, "forwarded");
        require(w.owedUsdc() == 10_000e6 && !w.releaseAllowed(), "debt");
        usdc.mint(BALLET, 10_000e6);
        usdc.setAllowance(BALLET, address(w), 10_000e6);
        vm.startPrank(BALLET);
        w.repay(4_000e6);
        require(w.owedUsdc() == 6_000e6 && !w.releaseAllowed(), "partial");
        w.repay(6_000e6);
        require(w.releaseAllowed(), "full");
        w.releaseDeed();
        vm.stopPrank();
        require(w.released(), "released");
    }
    function testWethBorrowForwarded() public {
        _accept();
        wDebt.set(BALLET, address(w), 1 ether);
        vm.prank(BALLET); w.borrowWeth(1 ether);
        require(weth.balanceOf(BALLET) == 1 ether, "weth forwarded");
        require(w.owedWeth() == 1 ether && w.owedUsdc() == 0, "weth debt");
    }
    function testDefaultLiquidationBlocksRelease() public {
        _accept();
        uDebt.set(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        vm.prank(CREDITOR); w.markDefault();
        vm.prank(CREDITOR); w.liquidateDeed();
        require(w.liquidated() && !w.releaseAllowed(), "liquidated");
        bool r; vm.prank(BALLET); try w.releaseDeed() { } catch { r = true; } require(r, "blocked");
    }
    function testFuzzRepayAmount(uint96 raw) public {
        uint256 amt = uint256(raw) % 10_000e6 + 1;
        _accept();
        uDebt.set(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        usdc.mint(BALLET, amt);
        usdc.setAllowance(BALLET, address(w), amt);
        uint256 before = w.outstanding18();
        vm.prank(BALLET); w.repay(amt);
        require(w.outstanding18() == before - amt * 1e12, "delta");
    }
    function testStaleOracleReverts() public {
        _accept(); uDebt.set(BALLET, address(w), 10_000e6); oracle.setStale();
        bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "stale");
    }
    function testLowHfReverts() public {
        _accept(); uDebt.set(BALLET, address(w), 10_000e6); pool.setHf(1.4e18);
        bool r; vm.prank(BALLET); try w.borrowUsdc(10_000e6) { } catch { r = true; } require(r, "hf");
    }
    function testReadiness() public {
        _accept();
        (bool ready, uint256 hf, uint256 floorETH, uint256 ethUsd,, bytes32 deed) = w.readiness();
        require(ready && hf == 2e18 && floorETH == 315 ether && ethUsd == 1600e18 && deed == bytes32(uint256(9)), "readiness");
    }
    function testBorrowBlockedAfterDefault() public {
        _accept();
        uDebt.set(BALLET, address(w), 20_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        vm.prank(CREDITOR); w.markDefault();
        bool r; vm.prank(BALLET); try w.borrowUsdc(1_000e6) { } catch { r = true; } require(r, "no draw after default");
    }
    function testCreditorReleasesAfterDefault() public {
        _accept();
        uDebt.set(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        vm.prank(CREDITOR); w.markDefault();
        usdc.mint(BALLET, 10_000e6);
        usdc.setAllowance(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.repay(10_000e6);
        require(!w.releaseAllowed(), "ballet blocked by default");
        bool r; vm.prank(BALLET); try w.releaseDeed() { } catch { r = true; } require(r, "ballet cannot release");
        vm.prank(CREDITOR); w.releaseDeed();
        require(w.released(), "creditor released");
    }
    function testInterestBlocksReleaseUntilRepaid() public {
        _accept();
        uDebt.set(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        uDebt.addInterest(BALLET, 100e6);
        usdc.mint(BALLET, 10_100e6);
        usdc.setAllowance(BALLET, address(w), 10_100e6);
        vm.prank(BALLET); w.repay(10_000e6);
        require(w.owedUsdc() == 0, "principal cleared");
        require(!w.releaseAllowed(), "interest still owed");
        (uint256 liveUsdc,) = w.liveDebt();
        require(liveUsdc == 100e6, "live interest");
        vm.prank(BALLET); w.repay(type(uint256).max);
        require(w.releaseAllowed(), "settled");
    }
    function testBorrowBlockedAfterRelease() public {
        _accept();
        uDebt.set(BALLET, address(w), 20_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        usdc.mint(BALLET, 10_000e6);
        usdc.setAllowance(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.repay(10_000e6);
        vm.prank(BALLET); w.releaseDeed();
        bool r; vm.prank(BALLET); try w.borrowUsdc(1_000e6) { } catch { r = true; } require(r, "no draw after release");
    }
    function testBalletCanBeCreditor() public {
        EWBMasterWrapper w2 = new EWBMasterWrapper(address(pool), address(usdc), address(uDebt), address(weth), address(wDebt), address(oracle), address(vault), address(nft), address(acct), BALLET);
        (bytes32 root, ) = _root();
        vm.prank(BALLET); w2.acceptDeed(bytes32(uint256(8)), root);
        require(w2.deedAccepted() && w2.creditor() == BALLET, "self-administered");
    }
    function testZeroCreditorReverts() public {
        bool r;
        try new EWBMasterWrapper(address(pool), address(usdc), address(uDebt), address(weth), address(wDebt), address(oracle), address(vault), address(nft), address(acct), address(0)) { } catch { r = true; }
        require(r, "zero creditor");
    }
    function testRepayCapsAtLiveDebt() public {
        _accept();
        uDebt.set(BALLET, address(w), 10_000e6);
        vm.prank(BALLET); w.borrowUsdc(10_000e6);
        usdc.mint(BALLET, 12_000e6);
        usdc.setAllowance(BALLET, address(w), 12_000e6);
        vm.prank(BALLET); w.repay(12_000e6);
        require(usdc.balanceOf(BALLET) == 12_000e6, "only the debt was pulled");
        require(w.owedUsdc() == 0 && w.releaseAllowed(), "settled");
    }
}
