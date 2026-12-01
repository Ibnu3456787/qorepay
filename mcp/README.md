# QorePay MCP — read-only chain access

The QoreChain MCP server (`@qorechain/mcp`, 14 tools) gives AI tools **read
access** to the chain: blocks, transactions, accounts, PQ key status, fee
estimates, simulations. It **never signs, never holds keys, never
broadcasts**.

## Add it to your MCP client

Copy `mcp-config.json` into your client config (Claude Code, Cursor, etc.):

```json
{
  "mcpServers": {
    "qorechain": {
      "command": "npx",
      "args": ["-y", "@qorechain/mcp"]
    }
  }
}
```

## Useful read-only queries for QorePay

Set `QOREPAY_ADDRESS` to the deployed contract address first (see
`../deployments.json` after deploy).

| Question | Tool / call |
|---|---|
| Invoice #N status | `read_contract` → QorePay `invoices(N)` |
| Agent rules for buyer B | `read_contract` → QorePay `agentLinks(B, agent)` |
| Merchant profile | `read_contract` → QorePay `merchants(0x...)` |
| Buyer escrow balance | `read_contract` → QorePay `balances(0x...)` |
| Was tx T hybrid-signed? | `get_pq_status` with target = tx hash |
| Account PQ key + window | `get_pq_status` with target = `qor1...` address |
| Fee estimate for a call | `estimate_fee` |
| Simulate before sending | `simulate_tx` |

## Terminal twin

```sh
npx -y @qorechain/qore-cli pq status <tx hash or address>
```

- Native tx: `tier: pqc, verified: true`
- EVM tx: `tier: classical, reason: evm_lane` (EVM txs carry no ML-DSA-87
  signature; protection there is the EVM window + QorePay's own `pqcVerify`
  checks on high-value execution)
