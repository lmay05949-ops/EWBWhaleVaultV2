import importlib.util
import pathlib
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("delegatee_gate", ROOT / "scripts/verify-delegatee-runtime.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
DELEGATEE = "0x" + "ab" * 20
DELEGATOR = "0x" + "cd" * 20
CODE = "0x60016000"
APPROVED = m.runtime_digest(CODE)


def addr(value):
    return "0x" + value.lower().replace("0x", "").rjust(64, "0")


def uint(value):
    return "0x%064x" % value


def mocked_rpc(**overrides):
    calls = []
    responses = {
        m.SELECTORS["owner"]: addr(m.BALLET),
        m.SELECTORS["recipient"]: addr(m.BALLET),
        m.SELECTORS["POOL"]: addr(m.POOL),
        m.SELECTORS["USDC"]: addr(m.USDC),
        m.SELECTORS["USDC_DEBT"]: addr(m.USDC_DEBT),
        m.SELECTORS["borrowCap"]: uint(20_000_000_000),
        m.SELECTORS["totalOutstanding"]: uint(0),
        m.SELECTORS["borrowAllowance"]: uint(20_000_000_000),
    }
    responses.update(overrides.get("responses", {}))

    def rpc(method, args):
        calls.append((method, args))
        if method == "eth_chainId":
            return overrides.get("chain", "0x1")
        if method == "eth_getBlockByNumber":
            return {"number": hex(m.BLOCK), "hash": overrides.get("header", m.HEADER)}
        if method == "eth_getCode":
            tag = args[1]
            if tag == hex(m.BLOCK):
                return overrides.get("pinned", CODE)
            return overrides.get("latest", CODE)
        if method == "eth_call":
            data = args[0]["data"]
            selector = data[2:10]
            if args[0]["to"].lower() == m.USDC_DEBT:
                return responses[m.SELECTORS["borrowAllowance"]]
            if selector in responses and responses[selector] is not None:
                return responses[selector]
            return None
        raise AssertionError(method)

    return rpc, calls


class DelegateeGateTests(unittest.TestCase):
    def run_fixture(self, **kwargs):
        rpc, calls = mocked_rpc(**kwargs)
        return m.verify(rpc, DELEGATEE, DELEGATOR, kwargs.get("approved", APPROVED)), calls

    def test_positive_baseline(self):
        evidence, calls = self.run_fixture()
        self.assertEqual(evidence["borrowCap"], "20000000000")
        self.assertEqual(evidence["borrowAllowance"], "20000000000")
        self.assertEqual(evidence["owner"], m.BALLET)
        methods = [c[0] for c in calls]
        self.assertEqual(methods[0], "eth_chainId")
        self.assertEqual(methods.count("eth_getBlockByNumber"), 3)
        self.assertEqual(methods.count("eth_getCode"), 2)
        self.assertIn("eth_call", methods)

    def test_missing_runtime(self):
        for kwargs in ({"pinned": "0x"}, {"latest": "0x"}):
            with self.assertRaisesRegex(RuntimeError, "empty or malformed"):
                self.run_fixture(**kwargs)

    def test_runtime_hash_mismatch(self):
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            self.run_fixture(pinned="0x1234")
        with self.assertRaisesRegex(RuntimeError, "invalid approved delegatee runtime SHA-256"):
            self.run_fixture(approved="")

    def test_missing_abi_reverts_fail_closed(self):
        for name in ("recipient", "POOL", "USDC_DEBT", "borrowCap", "totalOutstanding"):
            with self.assertRaisesRegex(RuntimeError, "missing or reverted delegatee getter: " + name):
                self.run_fixture(responses={m.SELECTORS[name]: None})

    def test_wrong_access_controls(self):
        with self.assertRaisesRegex(RuntimeError, "owner is not Ballet"):
            self.run_fixture(responses={m.SELECTORS["owner"]: addr(DELEGATOR)})
        with self.assertRaisesRegex(RuntimeError, "recipient is not Ballet"):
            self.run_fixture(responses={m.SELECTORS["recipient"]: addr(DELEGATOR)})

    def test_cap_and_outstanding_policy(self):
        with self.assertRaisesRegex(RuntimeError, "borrowCap exceeds the 20,000 USDC maximum"):
            self.run_fixture(responses={m.SELECTORS["borrowCap"]: uint(20_000_000_001)})
        with self.assertRaisesRegex(RuntimeError, "borrowCap is below the 20,000 USDC draw"):
            self.run_fixture(responses={m.SELECTORS["borrowCap"]: uint(10_000_000_000)})
        with self.assertRaisesRegex(RuntimeError, "totalOutstanding exceeds"):
            self.run_fixture(responses={m.SELECTORS["borrowCap"]: uint(20_000_000_000),
                                        m.SELECTORS["totalOutstanding"]: uint(20_000_000_001)})
        with self.assertRaisesRegex(RuntimeError, "cannot accommodate"):
            self.run_fixture(responses={m.SELECTORS["totalOutstanding"]: uint(1)})

    def test_aave_delegation_permission(self):
        with self.assertRaisesRegex(RuntimeError, "borrowAllowance from the settlement account is below 20,000"):
            self.run_fixture(responses={m.SELECTORS["borrowAllowance"]: uint(10_000_000_000)})

    def test_invalid_inputs(self):
        rpc, _ = mocked_rpc()
        for args in (
            ("0x" + "00" * 20, DELEGATOR, APPROVED),
            (DELEGATEE, m.BALLET, APPROVED),
            (DELEGATEE, DELEGATOR, ""),
        ):
            with self.assertRaises(RuntimeError):
                m.verify(rpc, *args)

    def test_policy_blocks_before_rpc(self):
        with patch.dict(m.os.environ, {}, clear=True), patch.object(m, "make_rpc") as rpc:
            with self.assertRaises(RuntimeError):
                m.main()
            rpc.assert_not_called()

    def test_ci_runs_delegatee_gate_before_activation_suite(self):
        workflow = (ROOT / ".github/workflows/erc6551-activation-gate-ci.yml").read_text()
        fork = workflow.split("  fork-preflight:", 1)[1].split("  aggregate-enforcement:", 1)[0]
        self.assertIn("python3 scripts/verify-delegatee-runtime.py", fork)
        self.assertIn("LIVE_DELEGATEE_RUNTIME_SHA256", fork)
        self.assertLess(
            fork.index("python3 scripts/verify-activation-runtime.py"),
            fork.index("python3 scripts/verify-delegatee-runtime.py"),
        )
        self.assertLess(
            fork.index("python3 scripts/verify-delegatee-runtime.py"),
            fork.index("Require actual activation suite"),
        )
        self.assertNotIn("continue-on-error", fork)


if __name__ == "__main__":
    unittest.main()
