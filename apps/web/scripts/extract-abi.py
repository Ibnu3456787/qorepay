#!/usr/bin/env python3
"""Regenerate src/qorepay/abi.ts from the Foundry build output.

Usage (from apps/web):
    (cd ../../contracts && forge build)   # with ~/.foundry/bin on PATH
    python3 scripts/extract-abi.py
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
SRC = ROOT.parents[1] / "contracts" / "out" / "QorePay.sol" / "QorePay.json"
DST = ROOT / "src" / "qorepay" / "abi.ts"

abi = json.loads(SRC.read_text())["abi"]
header = """// Generated from the Foundry build output — DO NOT EDIT BY HAND.
// Source: ../../../../contracts/out/QorePay.sol/QorePay.json
// Regenerate: (cd ../../../../contracts && forge build) then re-run the
// extraction in apps/web/scripts/extract-abi.py (see README).
// Contract: QorePay.sol (Solidity 0.8.24, solc 0.8.28).
// SPDX-License-Identifier: MIT

"""
DST.write_text(header + "export const QOREPAY_ABI = " + json.dumps(abi, indent=2) + " as const;\n")
print(f"wrote {DST} ({len(abi)} ABI entries)")
