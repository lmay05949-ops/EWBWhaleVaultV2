// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./EWBCollectiveLockGate.sol";
import "./EWBTokenBoundAccount.sol";

/// Read-only observations. No lending authorization, collateral valuation or custody.
contract EWBRightsInspection {
    struct Report {
        uint256 id;
        uint256 faceWei;
        uint256 start;
        uint256 end;
        bool active;
        bool exactScope;
        bool gateConfirmed;
        bool bridgeLinked;
        bool claimsERC721;
        bool claimsERC1155;
        address[3] holders;
        address[3] accounts;
        address[3] signers;
        uint256[3] nativeBalances;
    }

    function inspect(EWBCollectiveLockGate gate) external view returns (Report memory r) {
        require(block.chainid == 1, "mainnet only");
        EWBWhaleVaultFresh v = gate.vault();
        uint256[3] memory ids = [uint256(9332), 9246, 8949];
        r.id = v.tokenIdToLockId(ids[0]);
        require(r.id != 0, "missing lock");
        uint256[] memory actual;
        (actual, r.faceWei,, r.start, r.end, r.active,) = v.getLock(r.id);
        r.exactScope = actual.length == 3 && v.lockBound(r.id) && !v.lockLiquidated(r.id) && r.active
            && r.faceWei == 652 ether && r.end == r.start + 730 days;
        for (uint256 i; i < 3; ++i) {
            uint256 id = ids[i];
            r.exactScope = r.exactScope && actual[i] == id && v.isMintingRightLocked(id)
                && v.tokenIdToLockId(id) == r.id;
            r.holders[i] = IERC721OwnerOfFresh(v.COLLECTION()).ownerOf(id);
            address account = v.tokenAccount(id);
            r.accounts[i] = account;
            require(
                account.code.length > 0
                    && account
                        == IERC6551RegistryFresh(v.REGISTRY())
                            .account(v.accountImplementation(), v.ACCOUNT_SALT(), 1, v.COLLECTION(), id),
                "account"
            );
            (uint256 chain, address collection, uint256 tokenId) = IERC6551AccountFresh(account).token();
            require(chain == 1 && collection == v.COLLECTION() && tokenId == id, "binding");
            r.signers[i] = EWBTokenBoundAccount(payable(account)).signer();
            r.nativeBalances[i] = account.balance;
        }
        r.bridgeLinked = v.creditBridge() != address(0);
        r.claimsERC721 = claims(address(v), 0x80ac58cd);
        r.claimsERC1155 = claims(address(v), 0xd9b67a26);
        r.gateConfirmed = gate.confirmed();
    }

    function claims(address target, bytes4 id) private view returns (bool) {
        (bool ok, bytes memory data) = target.staticcall(abi.encodeWithSelector(bytes4(0x01ffc9a7), id));
        return ok && data.length == 32 && abi.decode(data, (uint256)) == 1;
    }
}
