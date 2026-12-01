#!/bin/bash
# §11 time-locked items — run AFTER 05:44 UTC 1 Dec 2026 (all three gates passed).
# Each call is a real testnet tx; output is logged to s11-log.txt (never faked).
# Usage: bash run-s11.sh
set -u
cd /home/hatch/workspace/qorechain/qorepay/agent
export NO_PROXY=localhost,127.0.0.1
LOG=/home/hatch/workspace/qorechain/qorepay/demo/s11-log.txt
echo "=== §11 run $(date -u +%FT%TZ) ===" | tee "$LOG"
echo "--- 1. finalizeRuling(#7) — judge 1 ruled REFUND, no appeal; expect invoice #7 Refunded" | tee -a "$LOG"
node evm.mjs DEPLOYER QorePay finalizeRuling '["7","0x"]' 2>&1 | tee -a "$LOG"
echo "--- 2. claimRelease(#2) — 1h auto-release after payment; expect 0.5 QOR to merchant" | tee -a "$LOG"
node evm.mjs MERCHANT QorePay claimRelease '["2","0x"]' 2>&1 | tee -a "$LOG"
echo "--- 3. subscription #1 period 2 — mintPeriodInvoice(1) → invoice #12" | tee -a "$LOG"
node evm.mjs MERCHANT QorePay mintPeriodInvoice '["1"]' 2>&1 | tee -a "$LOG"
echo "--- 3b. agent pays invoice #12 (0.4 QOR, bills) via NL instruction" | tee -a "$LOG"
node agent.mjs instruct "pay invoice #12" 2>&1 | tee -a "$LOG"
echo "--- 3c. merchant confirms delivery of #12" | tee -a "$LOG"
node evm.mjs MERCHANT QorePay confirmDelivery '["12","0x"]' 2>&1 | tee -a "$LOG"
echo "=== §11 done $(date -u +%FT%TZ) ===" | tee -a "$LOG"
