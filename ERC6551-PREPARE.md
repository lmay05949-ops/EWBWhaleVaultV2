# ERC-6551 preparation: what to run, in order

Nothing below has been run: there is no shell here, and no account implementation
is deployed. This is the owner's sequence, with the read-only steps marked.

## 0. The one missing address

`contracts/EWBTokenBoundAccount.sol` is source only. The registry needs an
**implementation address**, and there is none yet, so step 1 is a deployment the
owner does once. This is still outstanding: no deployment has been made or
authorised here, and the repository records no deployed implementation address.

```sh
forge create contracts/EWBTokenBoundAccount.sol:EWBTokenBoundAccount \
  --rpc-url "$RPC" --ledger        # no constructor argument
# record the deployed address as $IMPL
```

The registry itself needs no deployment: it is the standard's own, at
`0x000000006551c19487814612e58FE06813775758` on chain 1.

## 1. The values, fixed for both tokens

| Value | What |
| --- | --- |
| `$IMPL` | the address from step 0 — **not known yet** |
| `$SALT` | `0x0000000000000000000000000000000000000000000000000000000000000000` — or any salt the owner picks, recorded once |
| chainId | `1` |
| `$NFT` | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` — the EWB NFT collection (`docs/EWB-Counsel-Instruction.md:46`) |
| tokenId | `636` and `640` — the pair, passed as arguments, never hardcoded |

## 2. Derive the two account addresses — a read, before anything is created

```sh
cast call 0x000000006551c19487814612e58FE06813775758 \
  "account(address,bytes32,uint256,address,uint256)(address)" \
  $IMPL $SALT 1 $NFT 636 --rpc-url "$RPC"
cast call 0x000000006551c19487814612e58FE06813775758 \
  "account(address,bytes32,uint256,address,uint256)(address)" \
  $IMPL $SALT 1 $NFT 640 --rpc-url "$RPC"
```

Record both. They are deterministic: the same implementation, salt, chain, token
contract and token id always give the same address, and creating twice returns the
same one without a second `create2`.

## 3. Create the two accounts — the owner's transaction

```sh
cast send 0x000000006551c19487814612e58FE06813775758 \
  "createAccount(address,bytes32,uint256,address,uint256)(address)" \
  $IMPL $SALT 1 $NFT 636 --rpc-url "$RPC" --ledger
cast send 0x000000006551c19487814612e58FE06813775758 \
  "createAccount(address,bytes32,uint256,address,uint256)(address)" \
  $IMPL $SALT 1 $NFT 640 --rpc-url "$RPC" --ledger
```

Each emits `ERC6551AccountCreated(account, implementation, salt, chainId, tokenContract, tokenId)`.

## 4. Check both accounts, before any ETH goes near them

```sh
cast code $ACC --rpc-url "$RPC"                 # the ERC-1167 proxy and its 0x60 footer
cast call $ACC "token()(uint256,address,uint256)" --rpc-url "$RPC"
cast call $ACC "owner()(address)" --rpc-url "$RPC"   # the holder of the NFT
cast call $ACC "state()(uint256)" --rpc-url "$RPC"
```

`token()` must read `(1, $NFT, 636)` — a mismatch is refused by the ring-fence
(`revert NotBound`).

## 5. The ring-fence, then ETH

```sh
# the fence first: register the lock and the account it belongs to
cast send $FENCE "lock(address,uint256,uint128,uint64)(address)" \
  $NFT 636 315000000000000000000 <expiresAt> --rpc-url "$RPC" --ledger
cast send $FENCE "lock(address,uint256,uint128,uint64)(address)" \
  $NFT 640 315000000000000000000 <expiresAt> --rpc-url "$RPC" --ledger
# 315 + 315 = 630, the whole cap; a third lock reverts AboveRingFence
```

Then whoever funds the account sends ETH to it — a plain transfer, which
`receive()` accepts. The fence's `withdrawLock` now pays **the lock's ERC-6551
account**, not the holder's EOA; to take the ETH from the account to the wallet:

```sh
cast send $ACC "execute(address,uint256,bytes,uint8)(bytes)" \
  $WALLET <amount> 0x 0 --rpc-url "$RPC" --ledger   # from the NFT holder
```

If the lien is seized past expiry, the owner settles it with
`settleSeizure($NFT, 636)` after setting a non-zero `seizureRecipient`; it pays
that configured recipient, once, and no Circle address is assumed.

## What not to do, in one line each

- **Do not send ETH before a sale is settled**: the holder can drain the account
  before the transfer (EIP-6551 "Fraud Prevention"), and a buyer's ETH would be
  gone.
- **Do not transfer the NFT into its own account**: an ownership cycle makes both
  the token and everything in the account unreachable.
- **Do not rely on the 2,000 USDC approval** `0xc82A… → 0x4483…`: it is on the
  USDC token, not a credit delegation on the USDC debt token.
