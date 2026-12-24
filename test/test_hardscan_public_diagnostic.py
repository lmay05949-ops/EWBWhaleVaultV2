import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
ADDRESS = "0x" + "1" * 40
POOL = "0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2"
USDC = "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"
FAKE_CAST = """#!/usr/bin/env bash
printf '%s\\n' "$*" >> "$CAST_LOG"
case "$1" in
  chain-id) echo "${FAKE_CHAIN:-1}" ;;
  block-number) echo 26685510 ;;
  block)
    if [[ "${FAIL_BLOCK:-}" == 1 ]]; then echo "block unavailable" >&2; exit 1; fi
    if [[ "${REORG:-}" == 1 && "$2" == 26685510 ]] && [[ $(grep -c '^block 26685510 ' "$CAST_LOG") -gt 1 ]]; then
      printf '{"hash":"0x%064d","timestamp":"0x6574f8c0"}\\n' 1; exit 0
    fi
    printf '{"hash":"0x%064d","timestamp":"0x6574f8c0"}\\n' 0 ;;
  code) echo 0x6000 ;;
  storage) printf '0x%064d\\n' "${NONZERO_SLOT:-0}" ;;
  keccak) printf '0x%064d\\n' 1 ;;
  call)
    case "$3" in
      'funder()(address)'|'fundingAddress()(address)'|'implementation()(address)') echo "$TEST_ADDRESS" ;;
      'ADDRESSES_PROVIDER()(address)'|'getPoolDataProvider()(address)') echo "$TEST_ADDRESS" ;;
      'getPool()(address)') echo "$TEST_POOL" ;;
      'owner()(address)'|'oracle()(address)') echo "$TEST_ADDRESS" ;;
      'recipient()(address)') echo "$TEST_BENEFICIARY" ;;
      'USDC()(address)'|'usdc()(address)') echo "$TEST_USDC" ;;
      'settlement()(address)') echo "$TEST_SETTLEMENT" ;;
      'getReserveTokensAddresses(address)(address,address,address)')
        if [[ "${FAIL_RESERVE:-}" == 1 ]]; then echo "reserve unavailable" >&2; exit 1; fi
        printf '%s\\n%s\\n%s\\n' "$TEST_ADDRESS" "$TEST_ADDRESS" "$TEST_ADDRESS" ;;
      'UNDERLYING_ASSET_ADDRESS()(address)') echo "${DEBT_UNDERLYING:-$TEST_USDC}" ;;
      'getReserveConfigurationData(address)(uint256,uint256,uint256,uint256,uint256,bool,bool,bool,bool,bool)')
        printf '6\\n7500\\n8000\\n10500\\n1000\\ntrue\\ntrue\\nfalse\\ntrue\\nfalse\\n' ;;
      'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)')
        printf '1000000\\n100000\\n900000\\n8000\\n7500\\n2000000000000000000\\n' ;;
      'borrowCap()(uint256)') echo 10000000000 ;;
      'repaymentReserve()(uint256)') echo 100 ;;
      'totalOutstanding()(uint256)') echo 500 ;;
      'outstanding(address)(uint256)') echo 250 ;;
      'decimals()(uint8)') echo 6 ;;
      'balanceOf(address)(uint256)') echo 1000 ;;
      'allowance(address,address)(uint256)') echo 1000 ;;
      'paused()(bool)'|'useManualFloor()(bool)') echo false ;;
      'TIER_COUNT()(uint8)') echo 4 ;;
      'getTierFloorETH(uint8)(uint256)'|'getFloorPriceETH()(uint256)'|'getETHUSDPrice()(uint256)') echo 1000000000000000000 ;;
      'maxAttestationUsdc()(uint256)'|'attestationCount()(uint256)'|'settledUsdc()(uint256)'|'circleSettled()(bool)'|'layer()(address)'|'bridge()(address)') echo 0 ;;
      *) echo 0 ;;
    esac ;;
  *) echo "unexpected cast command: $*" >&2; exit 1 ;;
esac
"""


class PublicDiagnosticTest(unittest.TestCase):
    def run_diagnostic(self, extra_env):
        with tempfile.TemporaryDirectory() as temp:
            cast = Path(temp) / "cast"
            cast.write_text(FAKE_CAST)
            cast.chmod(0o755)
            log = Path(temp) / "calls"
            env = os.environ.copy()
            for name in (
                "EWB_DELEGATOR", "EWB_DRAW_DOWN_ADAPTER",
                "EWB_CIRCLE_SETTLEMENT_GATE", "EWB_CREDIT_BRIDGE",
                "EWB_REVOLVING_FACILITY",
            ):
                env.pop(name, None)
            env.update(
                PATH=temp + os.pathsep + env["PATH"],
                PUBLIC_RPC_URL="https://ethereum-rpc.publicnode.com",
                CAST_LOG=str(log),
                TEST_ADDRESS=ADDRESS,
                TEST_POOL=POOL,
                TEST_USDC=USDC,
                TEST_SETTLEMENT=ADDRESS,
                TEST_BENEFICIARY="0xc82A59594560A3010F336ebe2e9CC4794DCD46cf",
            )
            env.update(extra_env)
            result = subprocess.run(
                ["bash", "scripts/hardscan-public-diagnostic.sh"],
                cwd=ROOT, env=env, text=True, capture_output=True, check=False,
            )
            return result, log.read_text() if log.exists() else ""

    def test_missing_addresses_are_incomplete_not_zero(self):
        result, calls = self.run_diagnostic({})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("UNAVAILABLE Aave delegator", result.stdout)
        self.assertIn("UNAVAILABLE Circle settlement gate", result.stdout)
        self.assertIn("UNAVAILABLE Aave drawdown delegatee", result.stdout)
        self.assertIn("UNAVAILABLE CreditBridge:", result.stdout)
        self.assertIn("UNAVAILABLE Revolving facility:", result.stdout)
        self.assertIn("Combined facility accounting: UNVERIFIED", result.stdout)
        self.assertNotIn("borrowFor(", calls)

    def test_configured_routes_use_read_only_snapshot_calls(self):
        names = (
            "EWB_DELEGATOR", "EWB_DRAW_DOWN_ADAPTER",
            "EWB_CIRCLE_SETTLEMENT_GATE", "EWB_CREDIT_BRIDGE",
            "EWB_REVOLVING_FACILITY",
        )
        result, calls = self.run_diagnostic(dict.fromkeys(names, ADDRESS))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Financial HOLD remains", result.stdout)
        self.assertIn("borrowAllowance(address,address)", calls)
        self.assertIn("getReserveTokensAddresses(address)(address,address,address)", calls)
        self.assertIn("UNDERLYING_ASSET_ADDRESS()(address)", calls)
        self.assertIn("getReserveConfigurationData(address)", calls)
        self.assertIn("Aave USDC decoded reserve flags", result.stdout)
        self.assertIn("recipient()(address)", calls)
        self.assertIn("borrowCap()(uint256)", calls)
        self.assertIn("repaymentReserve()(uint256)", calls)
        self.assertIn("totalOutstanding()(uint256)", calls)
        self.assertIn("outstanding(address)(uint256)", calls)
        self.assertIn("CreditBridge configured USDC", result.stdout)
        self.assertIn("Actual USDC balance at Circle settlement", result.stdout)
        self.assertIn("CreditBridge funding address USDC allowance", result.stdout)
        self.assertIn("CreditBridge tiered oracle is responsive", result.stdout)
        self.assertIn("allowance(address,address)", calls)
        self.assertIn("--block 26685510", calls)
        self.assertEqual(calls.count("block-number "), 1)
        self.assertIn("Anchor block 26685510", result.stdout)
        self.assertNotIn("borrowFor(", calls)
        self.assertNotIn("send ", calls)

    def test_snapshot_block_failure_is_reported(self):
        result, _ = self.run_diagnostic({"FAIL_BLOCK": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("UNAVAILABLE snapshot block hash", result.stdout)
        self.assertNotIn("Aave V3:", result.stdout)

    def test_wrong_chain_stops_before_reading_positions(self):
        result, calls = self.run_diagnostic({"FAKE_CHAIN": "5"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("did not return Ethereum chain ID 1", result.stdout)
        self.assertNotIn("getUserAccountData", calls)

    def test_proxy_targets_are_read_without_transactions(self):
        result, calls = self.run_diagnostic({"NONZERO_SLOT": "1"})
        self.assertIn("implementation slot:", result.stdout)
        self.assertIn("beacon slot:", result.stdout)
        self.assertIn("Target " + ADDRESS + " runtime hash", result.stdout)
        self.assertIn("implementation()(address)", calls)
        self.assertNotIn("send ", calls)

    def test_custom_rpc_is_rejected(self):
        result, calls = self.run_diagnostic({"PUBLIC_RPC_URL": "https://example.com"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("expected the designated public diagnostic endpoint", result.stdout)
        self.assertEqual(calls, "")

    def test_missing_reserve_data_skips_debt_and_delegation(self):
        result, calls = self.run_diagnostic({
            "FAIL_RESERVE": "1", "EWB_DELEGATOR": ADDRESS,
            "EWB_DRAW_DOWN_ADAPTER": ADDRESS,
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("UNAVAILABLE Aave USDC variable debt token", result.stdout)
        self.assertNotIn("borrowAllowance(address,address)", calls)
        self.assertNotIn("call " + ADDRESS + " balanceOf(address)", calls)

    def test_wrong_debt_underlying_skips_delegation(self):
        result, calls = self.run_diagnostic({
            "DEBT_UNDERLYING": ADDRESS, "EWB_DELEGATOR": ADDRESS,
            "EWB_DRAW_DOWN_ADAPTER": ADDRESS,
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("underlying mismatch", result.stderr)
        self.assertNotIn("borrowAllowance(address,address)", calls)

    def test_snapshot_hash_change_is_reported(self):
        result, _ = self.run_diagnostic({"REORG": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("snapshot hash mismatch", result.stdout)
        self.assertIn("snapshot block hash could not be revalidated", result.stdout)


if __name__ == "__main__":
    unittest.main()
