import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path

import alloc

ADMIN = "0x74Ed6F462Ef4638dc10FFb05af285e8976Fb8DC9"
CONTRACT = "0x00000000000000000000000000000000000000c1"
POL = "0x00000000000000000000000000000000000000c2"
BEACON_ROOTS = "0x000f3df6d732807ef1319fb7b8bb8522d0beac02"


class AllocTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = Path(self.dir.name)

    def tearDown(self):
        self.dir.cleanup()

    def write(self, name, data):
        path = self.path / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data))
        return str(path)

    def build(self, accounts):
        dump = self.write("dump.json", {"accounts": accounts})
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            alloc.build(dump, ADMIN, "1000000000")
        return json.loads(out.getvalue())

    def test_build_keeps_contracts_and_the_admin(self):
        result = self.build(
            {
                ADMIN: {"nonce": 120, "balance": "0x1", "code": "0x"},
                CONTRACT: {"nonce": 1, "balance": "0x0", "code": "0x6001", "storage": {"0x1": "0x2", "0x3": "0x0"}},
                "0x00000000000000000000000000000000000000e0": {"nonce": 0, "balance": "0x5", "code": "0x"},
                BEACON_ROOTS: {"nonce": 0, "balance": "0x0", "code": "0x60", "storage": {"0x1": "0x2"}},
            }
        )
        self.assertEqual(sorted(result), sorted([ADMIN.lower(), CONTRACT]))
        self.assertEqual(result[ADMIN.lower()], {"balance": "1000000000ETH", "nonce": "0x78"})
        self.assertEqual(result[CONTRACT]["storage"], {"0x" + "1".rjust(64, "0"): "0x" + "2".rjust(64, "0")})

    def test_check_code_accepts_an_artifact_with_immutables(self):
        out = self.path / "out"
        self.write(
            "out/A.sol/A.json",
            {
                "deployedBytecode": {
                    "object": "0x6000aaaa6001",
                    "immutableReferences": {"1": [{"start": 2, "length": 2}]},
                }
            },
        )
        good = self.write("good.json", {CONTRACT: {"code": "0x6000bbbb6001"}})
        bad = self.write("bad.json", {CONTRACT: {"code": "0x6000bbbb6002"}})
        with contextlib.redirect_stdout(io.StringIO()):
            alloc.check_code(good, [str(out)])
        with self.assertRaises(SystemExit):
            alloc.check_code(bad, [str(out)])

    def test_check_time_allows_only_the_rule_slots(self):
        addresses = self.write("contractAddresses.json", {"root": {"Contract": CONTRACT, "tokens": {"PolToken": POL}}})
        rules = self.write("rules.json", {"allowed_time_slots": [{"contract": "root.tokens.PolToken", "slot": "0xc"}]})
        slot_c = "0x" + "c".rjust(64, "0")
        slot_1 = "0x" + "1".rjust(64, "0")
        base = {POL: {"storage": {slot_c: "0x1"}}, CONTRACT: {"storage": {slot_1: "0x1"}}}
        only_pol = self.write("a.json", base)
        shifted = self.write("b.json", {POL: {"storage": {slot_c: "0x2"}}, CONTRACT: {"storage": {slot_1: "0x1"}}})
        with contextlib.redirect_stdout(io.StringIO()):
            alloc.check_time(only_pol, shifted, addresses, rules)
        both = self.write("c.json", {POL: {"storage": {slot_c: "0x2"}}, CONTRACT: {"storage": {slot_1: "0x3"}}})
        with self.assertRaises(SystemExit) as error:
            alloc.check_time(only_pol, both, addresses, rules)
        self.assertIn("root.Contract: slot", str(error.exception))


if __name__ == "__main__":
    unittest.main()
