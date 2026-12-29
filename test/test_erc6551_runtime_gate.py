import importlib.util
import pathlib
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("runtime_gate", ROOT / "scripts/verify-activation-runtime.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
ADDRESS = "0x" + "ab" * 20
CODE = "0x60016000"  # Synthetic fixture, not certified production bytecode.


def mocked_rpc(*, pinned=CODE, latest=CODE, chain="0x1", hash_=m.HEADER, wrong_after=False):
    calls = []
    def rpc(method, args):
        calls.append((method, args))
        if method == "eth_chainId": return chain
        if method == "eth_getBlockByNumber":
            h = "0x" + "00" * 32 if wrong_after and sum(c[0]=="eth_getBlockByNumber" for c in calls)>1 else hash_
            return {"number": hex(m.BLOCK), "hash": h}
        if method == "eth_getCode":
            assert args[0] == ADDRESS
            return pinned if args[1] == hex(m.BLOCK) else latest
        raise AssertionError(method)
    return rpc, calls


class RuntimeGateTests(unittest.TestCase):
    def run_fixture(self, **kwargs):
        rpc, calls = mocked_rpc(**kwargs)
        with patch.object(m, "CERTIFIED_RUNTIME_SHA256", m.runtime_digest(CODE)):
            return m.verify(rpc, ADDRESS), calls

    def test_both_reads_and_header_recheck(self):
        result, calls = self.run_fixture()
        self.assertTrue(result)
        self.assertEqual(calls, [("eth_chainId", []),
            ("eth_getBlockByNumber", [hex(m.BLOCK), False]),
            ("eth_getCode", [ADDRESS, hex(m.BLOCK)]),
            ("eth_getCode", [ADDRESS, "latest"]),
            ("eth_getBlockByNumber", [hex(m.BLOCK), False])])

    def test_missing_pinned_code(self):
        with self.assertRaisesRegex(RuntimeError, "empty or malformed"):
            self.run_fixture(pinned="0x")

    def test_missing_latest_code(self):
        with self.assertRaisesRegex(RuntimeError, "empty or malformed"):
            self.run_fixture(latest="0x")

    def test_wrong_pinned_runtime(self):
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            self.run_fixture(pinned="0x1234")

    def test_wrong_latest_runtime(self):
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            self.run_fixture(latest="0x1234")

    def test_wrong_chain(self):
        with self.assertRaisesRegex(RuntimeError, "not Ethereum Mainnet"):
            self.run_fixture(chain="0x2")

    def test_wrong_header(self):
        with self.assertRaisesRegex(RuntimeError, "header mismatch"):
            self.run_fixture(hash_="0x"+"11"*32)

    def test_header_changed(self):
        with self.assertRaisesRegex(RuntimeError, "header mismatch"):
            self.run_fixture(wrong_after=True)

    def test_malformed_hex_and_approved_address(self):
        for value in ("0x", "0x1", "0xzz", "", None):
            with self.assertRaises(RuntimeError): m.runtime_digest(value)
        for address in ("", None, "0x"+"00"*20, "0x1"):
            with self.assertRaises(RuntimeError): m.validate_address(address)

    def test_approval_does_not_bypass_real_certificate(self):
        rpc, _ = mocked_rpc()
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            m.verify(rpc, ADDRESS)

    def test_policy_blocks_before_rpc(self):
        with patch.dict(m.os.environ, {}, clear=True), patch.object(m, "make_rpc") as rpc:
            with self.assertRaises(RuntimeError): m.main()
            rpc.assert_not_called()

    def test_ci_protected_job_and_order(self):
        workflow = (ROOT / ".github/workflows/erc6551-activation-gate-ci.yml").read_text()
        fork = workflow.split("  fork-preflight:", 1)[1].split("  aggregate-enforcement:", 1)[0]
        self.assertIn("environment: mainnet-fork-readonly", fork)
        self.assertIn("APPROVED_ACTIVATION_IMPLEMENTATION: ", fork)
        self.assertIn("python3 scripts/verify-activation-runtime.py", fork)
        self.assertLess(fork.index("Reject untrusted events"), fork.index("python3 scripts/verify-activation-runtime.py"))
        self.assertLess(fork.index("python3 scripts/verify-activation-runtime.py"), fork.index("Require actual activation suite"))
        self.assertIn("testCertifiedImplementationBound", fork)
        self.assertNotIn("continue-on-error", fork)

    def test_consistent_certificate(self):
        generator = (ROOT/"scripts/erc6551-activation-review.py").read_text()
        self.assertIn('CERTIFIED_RUNTIME_SHA256 = "'+m.CERTIFIED_RUNTIME_SHA256+'"', generator)


if __name__ == "__main__":
    unittest.main()
