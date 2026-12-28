// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

// Mainnet-fork certification only. No deployment, broadcast, funding
// fabrication, storage overrides, mocked protocol calls or new delegations.
// The authenticated runner independently checks the exact pinned block hash
// and implementation runtime at the pinned and latest block before this suite.
interface VmPR31 {
    function envString(string calldata name) external view returns (string memory);
    function envAddress(string calldata name) external view returns (address);
    function envBytes32(string calldata name) external view returns (bytes32);
    function createSelectFork(string calldata rpc, uint256 number) external returns (uint256);
    function createSelectFork(string calldata rpc) external returns (uint256);
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
}
interface IPR31Vault {
    function owner() external view returns (address);
    function isMintingRightLocked(uint256 id) external view returns (bool);
    function tokenIdLocked(uint256 id) external view returns (bool);
    function tokenIdToLockId(uint256 id) external view returns (uint256);
    function totalLockedFaceETH() external view returns (uint256);
    function lockCount() external view returns (uint256);
    function getLock(uint256 id) external view returns (
        uint256[] memory ids, uint256 faceETH, uint256 faceUSD,
        uint256 lockedAt, uint256 expiresAt, bool active, string memory purpose
    );
    function unlockMintingRights(uint256 id) external;
}
interface IPR31NFT {
    function ownerOf(uint256 id) external view returns (address);
}
interface IPR31Registry {
    function account(address implementation, bytes32 salt, uint256 chainId,
        address tokenContract, uint256 tokenId) external view returns (address);
}
interface IPR31Account {
    function token() external view returns (uint256, address, uint256);
    function owner() external view returns (address);
    function lienController() external view returns (address);
    function lienWETH() external view returns (uint128);
    function releaseLien() external;
}
interface IPR31Token {
    function balanceOf(address who) external view returns (uint256);
}
interface IPR31Debt is IPR31Token {
    function borrowAllowance(address delegator, address delegatee) external view returns (uint256);
}
struct PR31ReserveConfiguration { uint256 data; }
struct PR31ReserveData {
    PR31ReserveConfiguration configuration;
    uint128 liquidityIndex;
    uint128 currentLiquidityRate;
    uint128 variableBorrowIndex;
    uint128 currentVariableBorrowRate;
    uint128 currentStableBorrowRate;
    uint40 lastUpdateTimestamp;
    uint16 id;
    address aTokenAddress;
    address stableDebtTokenAddress;
    address variableDebtTokenAddress;
    address interestRateStrategyAddress;
    uint128 accruedToTreasury;
    uint128 unbacked;
    uint128 isolationModeTotalDebt;
}
interface IPR31Pool {
    function getReserveData(address asset) external view returns (PR31ReserveData memory);
    function getUserAccountData(address user) external view returns (
        uint256 collateral, uint256 debt, uint256 available,
        uint256 liquidationThreshold, uint256 ltv, uint256 healthFactor
    );
}
interface IPR31Delegatee {
    function POOL() external view returns (address);
    function USDC() external view returns (address);
    function USDC_DEBT() external view returns (address);
    function owner() external view returns (address);
    function recipient() external view returns (address);
    function borrowCap() external view returns (uint256);
    function totalOutstanding() external view returns (uint256);
    function outstanding(address delegator) external view returns (uint256);
    function borrowFor(address delegator, uint256 amount) external;
    function forwardUSDC(uint256 amount) external;
}

contract ActivationGateForkTest {
    VmPR31 private constant vm = VmPR31(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant PINNED_BLOCK = 26_727_996;
    uint256 private constant TERM = 730 days;
    uint256 private constant DRAW = 20_000e6;
    uint256 private constant MAX_AGGREGATE_OUTSTANDING = 20_000e6;
    uint256 private constant MIN_HF = 2e18;
    bytes32 private constant CERTIFIED_RUNTIME =
        0xfb7a7b30869efd1d498eac6ee17402930a5fd42d0dd017496fa4e609537909ce;
    address private constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant V1 = 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529;
    address private constant V2 = 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address private constant DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    // Historical predicted accounts for the old nonce-712 candidate. Not
    // approved account addresses: they must not be used as evidence of funding.
    address private constant OLD_5919 = 0xf7Cb755354D758d15860ead4965da7095bFc6EE9;
    address private constant OLD_761 = 0x9F1e1bb499Bf95829eBcb6fBd96655391A87A08A;
    address private constant OLD_871 = 0x3B918f70c7A6067aB05Ed9013d4531B71783f49C;

    string private rpc;
    address private implementation;
    address private controller;
    address private account;

    struct LockInfo {
        uint256[] ids;
        uint256 faceETH;
        uint256 lockedAt;
        uint256 expiresAt;
        bool active;
    }
    struct FundingSnapshot {
        uint256 ballet;
        uint256 delegateeBalance;
        uint256 debtBalance;
        uint256 outstanding;
        uint256 reserveLiquidity;
        uint256 allowance;
        bytes32 frozen;
        bytes32 activationLock;
    }

    function setUp() public {
        // No fallback RPC, no skip/return when credentials are missing.
        require(keccak256(bytes(vm.envString("PUBLISH_BATCH"))) == keccak256("false"), "publication not locked");
        require(keccak256(bytes(vm.envString("FINANCIAL_STATUS"))) == keccak256("HOLD"), "financial HOLD required");
        require(keccak256(bytes(vm.envString("SIGNING"))) == keccak256("DISABLED"), "signing not locked");
        require(keccak256(bytes(vm.envString("BROADCAST"))) == keccak256("DISABLED"), "broadcast not locked");
        rpc = vm.envString("MAINNET_FORK_RPC");
        require(bytes(rpc).length != 0, "authenticated RPC required");
        vm.createSelectFork(rpc, PINNED_BLOCK);
        require(block.chainid == 1 && block.number == PINNED_BLOCK, "wrong chain or pinned block");
        require(IPR31Vault(V1).owner() == BALLET && IPR31Vault(V2).owner() == BALLET, "WhaleVault custody mismatch");
    }

    // The existing certificate digests ASCII lowercase 0x-prefixed hex.
    // sha256(raw runtime bytes) does not match the published certificate.
    function _runtimeDigest(bytes memory code) private pure returns (bytes32) {
        require(code.length != 0, "implementation has no code");
        bytes memory hexText = new bytes(2 + code.length * 2);
        bytes16 alphabet = "0123456789abcdef";
        hexText[0] = 0x30;
        hexText[1] = 0x78;
        for (uint256 i; i < code.length; ++i) {
            uint8 b = uint8(code[i]);
            hexText[2 + i * 2] = alphabet[b >> 4];
            hexText[3 + i * 2] = alphabet[b & 15];
        }
        return sha256(hexText);
    }

    function _certifiedAccount() private returns (address result) {
        implementation = vm.envAddress("APPROVED_ACTIVATION_IMPLEMENTATION");
        require(implementation != address(0) && implementation != BALLET, "invalid reviewed implementation");
        require(_runtimeDigest(implementation.code) == CERTIFIED_RUNTIME, "activation runtime mismatch");
        result = IPR31Registry(REGISTRY).account(implementation, bytes32(0), 1, NFT, 5919);
        require(result != address(0) && result != implementation && result.code.length != 0, "canonical account not deployed");
        (uint256 chain, address collection, uint256 id) = IPR31Account(result).token();
        require(chain == 1 && collection == NFT && id == 5919, "account binding mismatch");
        require(IPR31NFT(NFT).ownerOf(5919) == BALLET && IPR31Account(result).owner() == BALLET, "settlement custody mismatch");
    }

    function testCertifiedImplementationBound() public {
        address pinnedAccount = _certifiedAccount();
        address pinnedImplementation = implementation;
        vm.createSelectFork(rpc);
        require(block.chainid == 1 && block.number >= PINNED_BLOCK, "invalid latest fork");
        require(_certifiedAccount() == pinnedAccount && implementation == pinnedImplementation, "account identity drift");
        // The historical predicted accounts are never relied on as authority.
        _checkHistoricalAccount(OLD_5919, pinnedAccount);
        _checkHistoricalAccount(OLD_761, address(0));
        _checkHistoricalAccount(OLD_871, address(0));
    }

    function _checkHistoricalAccount(address historical, address approved) private view {
        if (historical == approved) return;
        require(historical.code.length == 0, "unapproved historical account is not inert");
        require(historical.balance == 0 && IPR31Token(WETH).balanceOf(historical) == 0
                && IPR31Token(USDC).balanceOf(historical) == 0, "unapproved historical account has funds");
    }

    function _lock(uint256 lockId) private view returns (LockInfo memory l) {
        (l.ids, l.faceETH,, l.lockedAt, l.expiresAt, l.active,) = IPR31Vault(V2).getLock(lockId);
    }
    function _contains(uint256[] memory ids, uint256 tokenId) private pure returns (bool) {
        for (uint256 i; i < ids.length; ++i) if (ids[i] == tokenId) return true;
        return false;
    }
    function _lockDigest(address vault, uint256 tokenId) private view returns (bytes32) {
        IPR31Vault v = IPR31Vault(vault);
        uint256 id = v.tokenIdToLockId(tokenId);
        bool locked = v.isMintingRightLocked(tokenId);
        require(locked == v.tokenIdLocked(tokenId), "inconsistent lock flags");
        bytes32 record;
        if (id != 0) {
            (bool ok, bytes memory data) = vault.staticcall(abi.encodeCall(v.getLock, (id)));
            require(ok, "lock record unavailable");
            record = keccak256(data);
        }
        return keccak256(abi.encode(id, locked, record, IPR31NFT(NFT).ownerOf(tokenId)));
    }

    function _frozenDigest() private view returns (bytes32) {
        IPR31Vault v = IPR31Vault(V2);
        for (uint256 i; i < 2; ++i) {
            uint256 tokenId = i == 0 ? 636 : 640;
            require(IPR31NFT(NFT).ownerOf(tokenId) == BALLET, "frozen NFT custody changed");
            require(v.isMintingRightLocked(tokenId) && v.tokenIdLocked(tokenId), "frozen right unlocked");
            uint256 lockId = v.tokenIdToLockId(tokenId);
            require(lockId == 2, "historical frozen lock identity changed");
            LockInfo memory l = _lock(lockId);
            require(l.active && l.faceETH == 630 ether && _contains(l.ids, tokenId), "frozen lock record changed");
        }
        return keccak256(abi.encode(_lockDigest(V1, 636), _lockDigest(V1, 640),
            _lockDigest(V2, 636), _lockDigest(V2, 640)));
    }

    function testFrozenRightsUnchanged() public {
        bytes32 pinned = _frozenDigest();
        vm.createSelectFork(rpc);
        require(block.chainid == 1 && block.number >= PINNED_BLOCK, "invalid latest fork");
        require(_frozenDigest() == pinned, "frozen rights changed since pinned snapshot");
    }

    function _activationLock() private view returns (uint256 id, LockInfo memory l) {
        IPR31Vault v = IPR31Vault(V2);
        id = v.tokenIdToLockId(5919);
        require(id != 0 && id != 2 && v.isMintingRightLocked(5919) && v.tokenIdLocked(5919), "approved activation lock missing");
        l = _lock(id);
        require(l.active && l.ids.length == 1 && l.ids[0] == 5919, "activation lock scope mismatch");
        require(l.lockedAt != 0 && l.expiresAt >= l.lockedAt && l.expiresAt - l.lockedAt == TERM, "actual lock is not 730 days");
        require(block.timestamp < l.expiresAt, "activation lock already expired");
    }

    function _expectExpiryRevert(uint256 id, uint256 expiresAt) private {
        vm.prank(BALLET);
        (bool ok, bytes memory reason) = V2.call(abi.encodeCall(IPR31Vault.unlockMintingRights, (id)));
        require(!ok, "owner unlocked before maturity");
        // Exact expiry error, not NotOwner, outstanding debt, generic revert,
        // or missing selector. This intentionally fails on a debt-only vault.
        require(keccak256(reason) == keccak256(abi.encodeWithSignature("LockNotElapsed(uint256)", expiresAt))
             || keccak256(reason) == keccak256(abi.encodeWithSignature("LockNotExpired(uint256,uint256)", id, expiresAt)),
             "premature release not proven to be time-enforced");
    }

    function testPrematureRightsReleaseReverts() public {
        (uint256 id, LockInfo memory l) = _activationLock();
        bytes32 frozen = _frozenDigest();
        bytes32 locked = _lockDigest(V2, 5919);
        _expectExpiryRevert(id, l.expiresAt);
        vm.warp(l.expiresAt - 1); // time boundary only; never fund or alter storage
        _expectExpiryRevert(id, l.expiresAt);
        require(_lockDigest(V2, 5919) == locked && _frozenDigest() == frozen, "lock state mutated");
    }

    function _requireController() private {
        account = _certifiedAccount();
        controller = vm.envAddress("LIVE_LENDER_CONTROLLER");
        bytes32 expected = vm.envBytes32("LIVE_LENDER_CONTROLLER_CODEHASH");
        require(controller != address(0) && controller != BALLET && controller != implementation
                && controller != account && controller.code.length != 0 && expected != bytes32(0),
                "invalid lender controller identity");
        require(controller.codehash == expected, "lender controller codehash mismatch");
        IPR31Account a = IPR31Account(account);
        require(a.lienController() == controller && a.lienWETH() > 0, "no enforceable controller lien");
        require(IPR31Token(WETH).balanceOf(account) >= a.lienWETH(), "lien not covered by actual WETH");
    }

    function testLenderControllerAuthority() public {
        _requireController();
        uint128 amount = IPR31Account(account).lienWETH();
        vm.prank(BALLET);
        (bool ok, bytes memory reason) = account.call(abi.encodeCall(IPR31Account.releaseLien, ()));
        require(!ok && keccak256(reason) == keccak256(abi.encodeWithSignature("NotLienController()")), "owner release not rejected by lien authority");
        require(IPR31Account(account).lienController() == controller && IPR31Account(account).lienWETH() == amount, "lien state changed");
        // No privileged controller release or claimLien is exercised.
    }

    function _checkFunding(address delegator, address delegatee) private view returns (address reserve) {
        IPR31Pool pool = IPR31Pool(POOL);
        PR31ReserveData memory w = pool.getReserveData(WETH);
        PR31ReserveData memory u = pool.getReserveData(USDC);
        require(w.aTokenAddress.code.length > 0 && u.aTokenAddress.code.length > 0 && u.variableDebtTokenAddress == DEBT, "reserve identity mismatch");
        require(IPR31Token(w.aTokenAddress).balanceOf(delegator) > 0, "no genuine supplied WETH");
        (uint256 collateral,, uint256 available,,, uint256 hf) = pool.getUserAccountData(delegator);
        require(collateral > 0 && available > 0 && hf >= MIN_HF, "insufficient actual Aave position");
        require(IPR31Debt(DEBT).borrowAllowance(delegator, delegatee) >= DRAW, "no genuine delegation");
        reserve = u.aTokenAddress;
        require(IPR31Token(USDC).balanceOf(reserve) >= DRAW, "insufficient USDC reserve liquidity");
    }

    function testFundedDrawdownToBallet() public {
        _requireController();
        _activationLock();
        address delegator = vm.envAddress("LIVE_DELEGATOR");
        address delegatee = vm.envAddress("LIVE_DELEGATEE");
        bytes32 expectedDelegateeCodehash = vm.envBytes32("LIVE_DELEGATEE_CODEHASH");
        require(delegator != address(0) && delegator != BALLET && delegatee != address(0)
                && delegatee != delegator && delegatee != BALLET && delegatee != controller
                && delegatee != implementation && delegatee.code.length > 0, "invalid funded route");
        require(expectedDelegateeCodehash != bytes32(0) && delegatee.codehash == expectedDelegateeCodehash, "unapproved delegatee runtime");
        IPR31Delegatee d = IPR31Delegatee(delegatee);
        require(d.owner() == BALLET && d.recipient() == BALLET && d.POOL() == POOL
                && d.USDC() == USDC && d.USDC_DEBT() == DEBT, "delegatee route or custody mismatch");
        require(d.borrowCap() <= MAX_AGGREGATE_OUTSTANDING
                && d.totalOutstanding() <= d.borrowCap()
                && d.borrowCap() - d.totalOutstanding() >= DRAW,
            "delegatee cap or outstanding mismatch");
        address reserve = _checkFunding(delegator, delegatee);
        IPR31Token usdc = IPR31Token(USDC);
        IPR31Debt debt = IPR31Debt(DEBT);
        FundingSnapshot memory s = FundingSnapshot({
            ballet: usdc.balanceOf(BALLET), delegateeBalance: usdc.balanceOf(delegatee),
            debtBalance: debt.balanceOf(delegator), outstanding: d.outstanding(delegator),
            reserveLiquidity: usdc.balanceOf(reserve), allowance: debt.borrowAllowance(delegator, delegatee),
            frozen: _frozenDigest(), activationLock: _lockDigest(V2, 5919)
        });
        uint128 lienBefore = IPR31Account(account).lienWETH();
        // Locally impersonate the existing authorised owner, never sign or
        // broadcast. Borrow from actual fork reserves, without any new funding,
        // delegation approval, mock, storage write or substitute deployment.
        vm.prank(BALLET);
        d.borrowFor(delegator, DRAW);
        require(usdc.balanceOf(delegatee) == s.delegateeBalance + DRAW, "actual USDC borrowing not observed");
        vm.prank(BALLET);
        d.forwardUSDC(DRAW);
        require(usdc.balanceOf(BALLET) == s.ballet + DRAW && usdc.balanceOf(delegatee) == s.delegateeBalance, "Ballet settlement mismatch");
        require(usdc.balanceOf(reserve) + DRAW == s.reserveLiquidity, "reserve outflow mismatch");
        require(d.outstanding(delegator) == s.outstanding + DRAW, "principal delta mismatch");
        require(debt.borrowAllowance(delegator, delegatee) + DRAW == s.allowance, "delegation use mismatch");
        uint256 afterDebt = debt.balanceOf(delegator);
        // Variable-debt token scaled-balance rounding, at most two USDC base units.
        require(afterDebt >= s.debtBalance && afterDebt - s.debtBalance >= DRAW - 2
                && afterDebt - s.debtBalance <= DRAW + 2, "variable debt delta mismatch");
        (,,,,, uint256 health) = IPR31Pool(POOL).getUserAccountData(delegator);
        require(health >= MIN_HF, "post-borrow health factor below 2.0");
        require(IPR31Account(account).lienController() == controller && IPR31Account(account).lienWETH() == lienBefore
                && IPR31Token(WETH).balanceOf(account) >= lienBefore, "secured account lien changed");
        require(_frozenDigest() == s.frozen && _lockDigest(V2, 5919) == s.activationLock, "rights lock changed");
    }
}
