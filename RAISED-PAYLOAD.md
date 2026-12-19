# The payload raised: 10,000 USDC, the cap itself

Read-only. The payload was 5,000 USDC; raised, it is the **cap** — and one base
unit more reverts, so this is the largest delegation the builder will ever build.

## 1. The raised value

| Value | Amount |
| --- | --- |
| decimal | **10,000 USDC** (6 decimals) |
| base units | **10000000000** |
| in hex | **`0x2540be400`** — one 32-byte word, zero-padded |
| one base unit more | 10000000001 — **reverts** above the cap |

`EWBSignOnlyUSDC.VALUE` is now `10000000000`, and its comment says why: the cap
itself, not an average.

## 2. The calldata, 68 bytes

`approveDelegation(address,uint256)` on the USDC variable debt token
`0x72e95b8931767c79ba4eee721354d6e99a61d004`. Three lines, joined with no
spaces:

```
0xc04a8a10
0000000000000000000000002e4c26b33ae96823e1c37cdbcb28df0169a2738d
0000000000000000000000000000000000000000000000000000002540be400
```

Line 1 is the selector, line 2 the delegatee `0x2E4C…2738D` (24 zeros and its 40
hex digits) and line 3 the value, 55 zeros and `2540be400` — 8 + 64 + 64 = 136 hex
digits, 68 bytes.

This project's builder prints it and its checksum — the 5,000 payload's checksum is
recorded (`b1e22cb1…54a2`), and the raised one's is not, so take it from the
output rather than this file:

```sh
RPC_URL=$ETH_RPC_URL node scripts/payload-usdc-cap.mjs --amount 10000000000 --approve-only
cast calldata "approveDelegation(address,uint256)" 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D 10000000000 | tr -d '\n' | shasum -a 256
```

## 3. What raising it needs behind it

| Draw | WETH collateral, 1.5 floor | At the 8,100 bps LTV |
| --- | --- | --- |
| 5,000 USDC | 6.09 WETH | 4.2305 WETH |
| **10,000 USDC — raised** | **12.18 WETH** | **8.46 WETH** |

At the live $1,466.40 and the 84% liquidation threshold. Raising the ceiling
raises both numbers with it: the collateral the account must carry doubles, and
with collateral 0 on all three EWB accounts today, the raised payload is still a
delegation that draws nothing until that supply exists.

## 4. What a raised signature is, and is not

- **Is:** a ceiling of 10,000 USDC on what the delegatee may draw from the
  account that signs it — and it moves no USDC.
- **Is not:** a draw, a supply, or collateral. `approveDelegation` sets a figure
  rather than adding to one, so an allowance already at the cap offers nothing
  further to sign.
- **Never:** signed here. There is no key, and the wallet shows the delegatee, the
  value and the deadline before you confirm it.
