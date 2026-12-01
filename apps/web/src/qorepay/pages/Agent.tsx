// Agent page: the linked agent's on-chain rules (per-tx cap, daily cap, spent
// today, expiry, revoked) + link/revoke (owner) + merchant directory with
// reputation (completed invoices, disputes lost).
import { useMemo, useState } from "react";
import { parseEther } from "viem";
import { useAccount } from "wagmi";
import { QOREPAY_DEPLOYED } from "../config.js";
import { useAgentLink, useInvoices, useMerchantProfile } from "../hooks.js";
import { bytes32ToCategory, categoryToBytes32, formatQor, formatTs, shortAddress, todayDayId } from "../lib.js";
import { NotDeployed, TxResult, useQorePayWrite } from "../components/WritePanel.js";

function MerchantRow({ address }: { address: string }) {
  const { data: m } = useMerchantProfile(address);
  if (!m) return null;
  return (
    <tr>
      <td>{m.name || "—"}</td>
      <td>
        <code>{shortAddress(address)}</code>
      </td>
      <td>{m.completedInvoices.toString()}</td>
      <td>{m.disputesLost.toString()}</td>
      <td>{m.registered ? "yes" : "no"}</td>
    </tr>
  );
}

function AgentRules({ buyer, agent }: { buyer: string; agent: string }) {
  const { data: link, isLoading } = useAgentLink(
    buyer || undefined,
    agent || undefined,
  );
  if (!buyer || !agent) return <p>Enter a buyer and an agent address to read the on-chain link.</p>;
  if (isLoading) return <p>Reading link…</p>;
  if (!link || (link.perTxCap === 0n && link.dailyCap === 0n)) {
    return (
      <p>
        No agent link on chain for buyer <code>{shortAddress(buyer)}</code> → agent{" "}
        <code>{shortAddress(agent)}</code>. The agent cannot pay anything until the buyer links it below.
      </p>
    );
  }
  const spentToday = link.dayId === todayDayId() ? link.spentToday : 0n;
  const expired = Date.now() / 1000 > Number(link.expiry);
  return (
    <div style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem" }}>
      <p style={{ margin: "0.25rem 0" }}>
        <strong>Status:</strong>{" "}
        {link.revoked ? "⛔ revoked" : expired ? "⌛ expired" : "✅ active"}
      </p>
      <ul style={{ margin: "0.25rem 0" }}>
        <li>Per-transaction cap: {formatQor(link.perTxCap)}</li>
        <li>Daily cap: {formatQor(link.dailyCap)}</li>
        <li>Spent today: {formatQor(spentToday)} (remaining today: {formatQor(link.dailyCap - spentToday)})</li>
        <li>Link expiry: {formatTs(link.expiry)}</li>
        <li>Revoked: {link.revoked ? "yes" : "no"}</li>
      </ul>
      <p style={{ margin: "0.25rem 0" }}>
        <small>
          Caps are enforced <em>in the contract</em> on every <code>agentPay</code>: the agent can only pay
          existing Pending invoices, only up to these caps, and never after expiry or revocation.
        </small>
      </p>
    </div>
  );
}

export function AgentPage() {
  const { address } = useAccount();
  const w = useQorePayWrite();
  const w2 = useQorePayWrite();
  const [buyer, setBuyer] = useState("");
  const [agent, setAgent] = useState("");
  const [perTx, setPerTx] = useState("1");
  const [daily, setDaily] = useState("3");
  const [expiryHours, setExpiryHours] = useState("24");
  const [catCaps, setCatCaps] = useState("bills:1, goods:2");
  const [merchantName, setMerchantName] = useState("");

  const { data: invoices } = useInvoices();
  const merchants = useMemo(() => {
    const seen = new Set<string>();
    for (const inv of invoices ?? []) seen.add(inv.merchant.toLowerCase());
    return [...seen];
  }, [invoices]);

  const buyerForRules = buyer || address || "";
  const agentForRules = agent || "";

  return (
    <section>
      <h2>Agent &amp; merchants</h2>
      {!QOREPAY_DEPLOYED && <NotDeployed />}

      <h3>Linked agent rules (on-chain)</h3>
      <p>
        <label>
          Buyer{" "}
          <input value={buyer} onChange={(e) => setBuyer(e.target.value)} placeholder={address ?? "0x…"} size={44} />
        </label>{" "}
        <label>
          Agent{" "}
          <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="0x… (agent session key)" size={44} />
        </label>
      </p>
      <AgentRules buyer={buyerForRules} agent={agentForRules} />

      <h3>Link / revoke agent (buyer = you)</h3>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          const cats: `0x${string}`[] = [];
          const caps: bigint[] = [];
          for (const part of catCaps.split(",")) {
            const [name, cap] = part.split(":").map((s) => s.trim());
            if (!name || !cap) continue;
            cats.push(categoryToBytes32(name));
            caps.push(parseEther(cap));
          }
          const expiry = BigInt(Math.floor(Date.now() / 1000) + Number(expiryHours) * 3600);
          await w.send("linkAgent", [agent as `0x${string}`, parseEther(perTx || "0"), parseEther(daily || "0"), expiry, cats, caps]);
        }}
        style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
      >
        <p style={{ marginTop: 0 }}>
          <small>
            Mirrors the native-lane authenticator: per-tx + daily caps, category caps, expiry, revoke. The
            agent key holds no money — it can only spend the buyer's deposited balance, invoice by invoice.
          </small>
        </p>
        <label>
          Agent address{" "}
          <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="0x…" size={44} required />
        </label>
        <br />
        <label>
          Per-tx cap (QOR){" "}
          <input value={perTx} onChange={(e) => setPerTx(e.target.value)} inputMode="decimal" size={6} required />
        </label>{" "}
        <label>
          Daily cap (QOR){" "}
          <input value={daily} onChange={(e) => setDaily(e.target.value)} inputMode="decimal" size={6} required />
        </label>{" "}
        <label>
          Expiry (hours){" "}
          <input value={expiryHours} onChange={(e) => setExpiryHours(e.target.value)} inputMode="numeric" size={5} required />
        </label>
        <br />
        <label>
          Category caps (“name:QOR, …”){" "}
          <input value={catCaps} onChange={(e) => setCatCaps(e.target.value)} size={32} />
        </label>
        <br />
        <button type="submit" disabled={!QOREPAY_DEPLOYED || w.isPending || !address}>
          Link agent
        </button>{" "}
        <button
          type="button"
          disabled={!QOREPAY_DEPLOYED || w.isPending || !address || !agent}
          onClick={() => w.send("revokeAgent", [agent as `0x${string}`])}
        >
          Revoke agent
        </button>
        <TxResult w={w} />
      </form>

      <h3>Merchant directory &amp; reputation</h3>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          await w2.send("registerMerchant", [merchantName]);
        }}
        style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
      >
        <label>
          Register as merchant — display name{" "}
          <input value={merchantName} onChange={(e) => setMerchantName(e.target.value)} placeholder="e.g. Toko Kopi Labib" size={30} required />
        </label>{" "}
        <button type="submit" disabled={!QOREPAY_DEPLOYED || w2.isPending || !address}>
          Register merchant
        </button>
        <TxResult w={w2} />
      </form>
      {merchants.length === 0 ? (
        <p>No merchants seen on chain yet (the directory is built from invoices created so far).</p>
      ) : (
        <table style={{ borderCollapse: "collapse" }}>
          <thead>
            <tr>
              <th style={{ textAlign: "left", paddingRight: "1rem" }}>Name</th>
              <th style={{ textAlign: "left", paddingRight: "1rem" }}>Address</th>
              <th style={{ textAlign: "left", paddingRight: "1rem" }}>Completed invoices</th>
              <th style={{ textAlign: "left", paddingRight: "1rem" }}>Disputes lost</th>
              <th style={{ textAlign: "left" }}>Registered</th>
            </tr>
          </thead>
          <tbody>
            {merchants.map((m) => (
              <MerchantRow key={m} address={m} />
            ))}
          </tbody>
        </table>
      )}
      <p>
        <small>
          Categories seen on chain:{" "}
          {[...new Set((invoices ?? []).map((i) => bytes32ToCategory(i.category)))].join(", ") || "—"}
        </small>
      </p>
    </section>
  );
}
