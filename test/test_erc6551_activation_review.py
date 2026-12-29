import importlib.util
import json
import pathlib
import tempfile
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
specification = importlib.util.spec_from_file_location("review", ROOT / "scripts/erc6551-activation-review.py")
m = importlib.util.module_from_spec(specification)
specification.loader.exec_module(m)


def baseline(**overrides):
    args = dict(block=26728180, chain_id=1, nonce=712, latest_nonce=712, pending_nonce=712,
                gas_price="45239439", implementation="0x"+"11"*20,
                implementation_source="explicit review candidate",
                creation_sha=m.CERTIFIED_CREATION_SHA256,
                runtime_sha=m.CERTIFIED_RUNTIME_SHA256,
                deployed_code_bytes=100, deployed_runtime_sha=m.CERTIFIED_RUNTIME_SHA256)
    args.update(overrides)
    return m.review(**args)


class ReviewGateTests(unittest.TestCase):
    def closed(self, r):
        self.assertFalse(r["deploymentGate"]["deploymentAllowed"])
        self.assertFalse(r["deploymentGate"]["accountsAllowed"])
        self.assertFalse(r["accountActivationGate"]["accountsAllowed"])
        self.assertFalse(r["financialGate"]["drawdownAllowed"])
        self.assertFalse(r["publishBatch"])
        self.assertFalse(r["signingEnabled"])
        self.assertFalse(r["broadcastEnabled"])
        self.assertEqual(r["financialStatus"], "HOLD")
        self.assertIsNone(r["drawdownWiring"])
        self.assertEqual(r["transactions"], [])
        self.assertEqual(r["lienEnforcement"]["transactions"], [])

    def test_matching_runtime_still_closed(self):
        r=baseline()
        self.assertTrue(r["deploymentGate"]["implementationVerified"])
        self.closed(r)

    def test_empty_code_even_matching_digest(self):
        r=baseline(deployed_code_bytes=0)
        self.assertFalse(r["deploymentGate"]["runtimeMatchesCertified"])
        self.assertFalse(r["deploymentGate"]["implementationVerified"])
        self.closed(r)

    def test_runtime_mismatch(self):
        r=baseline(deployed_runtime_sha="f"*64)
        self.assertFalse(r["deploymentGate"]["implementationVerified"])
        self.closed(r)

    def test_local_artifact_mismatches(self):
        for key in ["creation_sha", "runtime_sha"]:
            r=baseline(**{key:"0"*64})
            self.assertFalse(r["deploymentGate"]["implementationVerified"])
            self.closed(r)

    def test_nonce_drift(self):
        for changes in [{"latest_nonce":713},{"pending_nonce":713}]:
            r=baseline(**changes)
            self.assertFalse(r["nonceCheck"]["matches"])
            self.closed(r)

    def test_bad_input(self):
        for changes in [{"chain_id":2},{"block":0},{"nonce":-1},
                        {"pending_nonce":True},{"deployed_code_bytes":-1},
                        {"implementation":"0x"+"00"*20},{"implementation_source":"approved"}]:
            with self.assertRaises(ValueError):
                baseline(**changes)

    def test_exact_policy(self):
        m.enforce_policy(m.POLICY)
        for key in m.POLICY:
            for value in ["", "true"]:
                with self.assertRaises(RuntimeError):
                    m.enforce_policy(dict(m.POLICY, **{key:value}))
        with self.assertRaises(RuntimeError):
            m.enforce_policy({})

    def test_canonical_digest(self):
        self.assertEqual(m.digest("0xABCDEF"), m.digest("0xabcdef"))
        for value in ["0x1","deadbeef","0xzz","0x 12"]:
            with self.assertRaises(ValueError):
                m.digest(value)

    def test_spec_is_descriptive(self):
        r=baseline()
        s=r["drawdownWiringSpec"]
        self.assertEqual(s["recipient"],m.OWNER)
        self.assertEqual(s["settlementAccountId"],"5919")
        self.assertEqual(s["facilityValueUsdc"],"20000000000")
        self.assertEqual(s["maxAggregateOutstandingUsdc"],"20000000000")
        self.assertEqual(s["drawdownUsdc"],"20000000000")
        self.assertNotIn("500000000000",json.dumps(s))
        dv=s["delegateeVerification"]
        self.assertEqual(dv["proposedDelegatee"],"0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D")
        self.assertFalse(dv["abiMatch"])
        self.assertFalse(dv["accepted"])
        self.assertEqual(dv["verdict"],"NOT_A_DRAWDOWN_DELEGATEE")
        self.assertEqual(dv["accessControl"]["owner"],m.OWNER)
        self.assertEqual(dv["aaveDelegation"]["borrowAllowanceFromSettlementAccount"],"0")
        self.assertIsNone(s["target"])
        self.assertIsNone(s["settlementAccount"])
        self.assertFalse(s["targetVerified"])
        self.assertEqual(r["accountActivationGate"]["frozenRights"],[636,640])
        self.assertEqual(r["accountActivationGate"]["lockDurationSeconds"],63072000)
        self.assertEqual(r["lienEnforcement"]["claimLien"],"FAIL_CLOSED")
        w=r["drawdownWiringSpec"]["wiring20k"]
        self.assertEqual(w["sourceAccount"],"0xf7Cb755354D758d15860ead4965da7095bFc6EE9")
        self.assertEqual(w["targetDelegatee"],"0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D")
        self.assertEqual(w["amountUsdc"],"20000000000")
        self.assertEqual(w["classification"],"APPROVE_DELEGATION_CAP_NOT_FUNDED_BALANCE")
        self.assertIsNone(w["settlementRecipient"])

    def test_tracked_payload_quarantined(self):
        tracked=json.loads((ROOT/"deploy/erc6551-activation-unsigned.json").read_text())
        self.closed(tracked)
        self.assertEqual(tracked["status"],"BLOCKED_DRY_RUN")

    def test_publication_workflow_read_only(self):
        source=(ROOT/".github/workflows/erc6551-activation-payload.yml").read_text()
        self.assertIn("contents: read",source)
        self.assertIn("persist-credentials: false",source)
        for invalid in ("contents: write","git push","git commit","upload-artifact","--broadcast"):
            self.assertNotIn(invalid,source)

    def test_cli_does_not_write_payload(self):
        impl="0x"+"11"*20
        calls=[]
        def fake(*args):
            calls.append(args)
            if args[:2]==("cast","block-number"): return "26728180"
            if args[:2]==("cast","chain-id"): return "1"
            if args[:2]==("cast","nonce"): return "712"
            if args[:2]==("cast","gas-price"): return "45239439"
            if args[:2]==("cast","compute-address"): return impl
            if args[:2]==("cast","code"): return "0x"
            if args[:2]==("forge","inspect"): return "0x1234"
            raise AssertionError(args)
        with tempfile.TemporaryDirectory() as tmp, patch.dict(m.os.environ,m.POLICY,clear=True), patch.object(m,"command",side_effect=fake), patch("builtins.print") as out:
            previous=m.os.getcwd()
            try:
                m.os.chdir(tmp)
                with self.assertRaisesRegex(RuntimeError,"artifact certification mismatch"):
                    m.main()
                self.assertEqual(list(pathlib.Path(tmp).iterdir()),[])
                r=json.loads(out.call_args.args[0])
                self.closed(r)
                self.assertFalse(r["deploymentGate"]["hasCode"])
                self.assertFalse(r["deploymentGate"]["implementationVerified"])
            finally:
                m.os.chdir(previous)
        self.assertEqual(sum(c[:2]==("cast","nonce") for c in calls),3)

    def test_policy_rejects_before_network(self):
        with patch.dict(m.os.environ, {}, clear=True), patch.object(m,"command") as cmd:
            with self.assertRaises(RuntimeError): m.main()
            cmd.assert_not_called()


if __name__ == "__main__":
    unittest.main()
