#!/usr/bin/env python3
"""
Turn an anvil state dump into an L1 genesis alloc for ethereum-package, and check it.

Commands:
  build <dump> <admin> <admin-balance-eth>
      Print the alloc: every account with code, and the admin with its nonce.
  check-code <alloc> <out-dir>...
      Fail if a code in the alloc is not the deployed bytecode of a compiled artifact.
  check-time <alloc> <shifted-alloc> <contract-addresses> <rules>
      Fail if a storage slot differs between two bakes run at different times and
      block heights, unless a rule allows it.
"""

import json
import sys
from pathlib import Path

# The L1 genesis already has these system contracts, and anvil fills the history
# and beacon roots ones with the bake chain's block hashes and roots.
SYSTEM_CONTRACTS = {
    "0x000f3df6d732807ef1319fb7b8bb8522d0beac02",  # EIP-4788 beacon roots
    "0x0000f90827f1c53a10cb7a02335b175320002935",  # EIP-2935 history storage
    "0x00000961ef480eb55e80d19ad83579a64c007002",  # EIP-7002 withdrawal requests
    "0x0000bbddc7ce488642fb579f8b00f3a590007251",  # EIP-7251 consolidation requests
    "0x4e59b44847b379578588920ca78fbf26c0b4956c",  # CREATE2 deployer, set by the package
}


def to_hex(value):
    return hex(value) if isinstance(value, int) else value


def word(value):
    return "0x" + value[2:].rjust(64, "0")


def build(dump_path, admin, admin_balance_eth):
    alloc = {}
    for address, account in json.load(open(dump_path))["accounts"].items():
        address = address.lower()
        code = account.get("code") or "0x"
        if address == admin.lower():
            # Same balance as the package's prefunded entry, which the genesis merges first.
            alloc[address] = {"balance": f"{admin_balance_eth}ETH", "nonce": to_hex(account["nonce"])}
        elif code != "0x" and address not in SYSTEM_CONTRACTS:
            alloc[address] = {
                "balance": to_hex(account["balance"]),
                "code": code,
                "nonce": to_hex(account["nonce"]),
                # Some anvil versions keep the slots a transaction cleared, which read as zero anyway.
                "storage": {word(k): word(v) for k, v in (account.get("storage") or {}).items() if int(v, 16) != 0},
            }
    json.dump(alloc, sys.stdout, sort_keys=True)


def masked(code, references):
    """Zero the immutable values, which the constructor writes into the code."""
    data = bytearray.fromhex(code[2:])
    for ref in references:
        data[ref["start"] : ref["start"] + ref["length"]] = bytes(ref["length"])
    return bytes(data)


def check_code(alloc_path, out_dirs):
    # Deployed bytecode of every artifact, by length, with its immutable references.
    artifacts = {}
    for out in out_dirs:
        for path in Path(out).rglob("*.json"):
            if "build-info" in path.parts:
                continue
            artifact = json.loads(path.read_text())
            deployed = artifact.get("deployedBytecode") or {}
            code = deployed.get("object") or "0x"
            if not isinstance(code, str) or len(code) <= 2:
                continue
            references = [r for refs in (deployed.get("immutableReferences") or {}).values() for r in refs]
            artifacts.setdefault(len(code), []).append((masked(code, references), references))
    unknown = []
    for address, account in json.load(open(alloc_path)).items():
        code = account.get("code")
        if not code:
            continue
        candidates = artifacts.get(len(code), [])
        if not any(masked(code, references) == expected for expected, references in candidates):
            unknown.append(address)
    if unknown:
        sys.exit(f"{alloc_path}: no compiled artifact has the code at {', '.join(sorted(unknown))}.")
    print(f"{alloc_path}: every code matches a compiled artifact.")


def names(contract_addresses):
    found = {}

    def walk(node, path):
        if isinstance(node, dict):
            for key, value in node.items():
                walk(value, f"{path}.{key}" if path else key)
        elif isinstance(node, str) and node.startswith("0x") and len(node) == 42:
            found.setdefault(node.lower(), path)

    walk(json.load(open(contract_addresses)), "")
    return found


def check_time(alloc_path, shifted_path, contract_addresses, rules_path):
    alloc, shifted = json.load(open(alloc_path)), json.load(open(shifted_path))
    by_address = names(contract_addresses)
    allowed = {(r["contract"], word(r["slot"])) for r in json.load(open(rules_path))["allowed_time_slots"]}
    problems = []
    for address in sorted(set(alloc) | set(shifted)):
        a, b = alloc.get(address), shifted.get(address)
        name = by_address.get(address, address)
        if a is None or b is None:
            problems.append(f"{name}: in one bake only")
            continue
        for field in ("code", "nonce", "balance"):
            if a.get(field) != b.get(field):
                problems.append(f"{name}: {field} differs")
        sa, sb = a.get("storage", {}), b.get("storage", {})
        for slot in sorted(set(sa) | set(sb)):
            if sa.get(slot) != sb.get(slot) and (name, slot) not in allowed:
                problems.append(f"{name}: slot {slot} differs ({sa.get(slot)} and {sb.get(slot)})")
    if problems:
        sys.exit("The baked state depends on the bake time or block height:\n" + "\n".join(problems))
    print(f"{alloc_path}: no storage depends on the bake time or block height, beyond the allowed slots.")


if __name__ == "__main__":
    command, args = sys.argv[1], sys.argv[2:]
    if command == "build":
        build(*args)
    elif command == "check-code":
        check_code(args[0], args[1:])
    elif command == "check-time":
        check_time(*args)
    else:
        sys.exit(__doc__)
