// Shared read hooks for QorePay contract state (viem + wagmi, testnet only).
import { useQuery } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { getPublicClient } from "wagmi/actions";
import { config } from "../wagmi.js";
import { QOREPAY_ABI } from "./abi.js";
import { EVM_CHAIN_ID, QOREPAY_ADDRESS, QOREPAY_DEPLOYED } from "./config.js";

export interface Invoice {
  id: bigint;
  merchant: string;
  buyer: string;
  amount: bigint;
  expiry: bigint;
  paidAt: bigint;
  autoReleaseAt: bigint;
  category: `0x${string}`;
  memo: string;
  status: number;
  subscriptionId: bigint;
}

export interface MerchantProfile {
  name: string;
  payout: string;
  completedInvoices: bigint;
  disputesLost: bigint;
  registered: boolean;
}

export interface AgentLink {
  perTxCap: bigint;
  dailyCap: bigint;
  spentToday: bigint;
  dayId: bigint;
  expiry: bigint;
  revoked: boolean;
}

export interface DisputeState {
  opener: string;
  evidenceNote: string;
  firstJudge: string;
  firstRulingRelease: boolean;
  rulingAt: bigint;
  appealed: boolean;
  appellant: string;
  appealBond: bigint;
  appealJudge: string;
  resolved: boolean;
}

function client() {
  return getPublicClient(config, { chainId: EVM_CHAIN_ID });
}

async function read<T>(functionName: string, args: unknown[] = []): Promise<T> {
  const c = client();
  if (!c) throw new Error("No public client for chain 9800");
  return c.readContract({
    address: QOREPAY_ADDRESS,
    abi: QOREPAY_ABI,
    functionName: functionName as never,
    args: args as never,
  }) as Promise<T>;
}

/** All invoices, newest first. Empty (with `deployed === false`) before deploy. */
export function useInvoices() {
  const [refreshKey, setRefreshKey] = useState(0);
  const query = useQuery({
    queryKey: ["qorepay-invoices", refreshKey],
    queryFn: async (): Promise<Invoice[]> => {
      if (!QOREPAY_DEPLOYED) return [];
      const next = await read<bigint>("nextInvoiceId");
      const ids: bigint[] = [];
      for (let i = 1n; i < next; i++) ids.push(i);
      if (ids.length === 0) return [];
      // Multicall3 is not deployed on the diana testnet (chain 9800) and the
      // chain definition carries no multicall3 address, so viem's multicall
      // throws. Read each invoice with a plain eth_call instead.
      const settled = await Promise.all(
        ids.map(async (id) => {
          try {
            const v = await read<[
              bigint, string, string, bigint, bigint, bigint, bigint, `0x${string}`, string, number, bigint,
            ]>("invoices", [id]);
            return {
              id, merchant: v[1], buyer: v[2], amount: v[3], expiry: v[4],
              paidAt: v[5], autoReleaseAt: v[6], category: v[7], memo: v[8],
              status: v[9], subscriptionId: v[10],
            } satisfies Invoice;
          } catch {
            return null;
          }
        }),
      );
      return settled.filter((x): x is Invoice => x !== null).reverse();
    },
    refetchInterval: 15_000,
  });
  return { ...query, refresh: () => setRefreshKey((k) => k + 1) };
}

export function useMerchantProfile(address: string | undefined) {
  return useQuery({
    queryKey: ["qorepay-merchant", address],
    queryFn: async (): Promise<MerchantProfile | null> => {
      if (!QOREPAY_DEPLOYED || !address) return null;
      const v = await read<[string, string, bigint, bigint, boolean]>("merchants", [address as `0x${string}`]);
      return { name: v[0], payout: v[1], completedInvoices: v[2], disputesLost: v[3], registered: v[4] };
    },
    enabled: Boolean(address) && QOREPAY_DEPLOYED,
  });
}

export function useAgentLink(buyer: string | undefined, agent: string | undefined) {
  return useQuery({
    queryKey: ["qorepay-agent-link", buyer, agent],
    queryFn: async (): Promise<AgentLink | null> => {
      if (!QOREPAY_DEPLOYED || !buyer || !agent) return null;
      const v = await read<[bigint, bigint, bigint, bigint, bigint, boolean]>("agentLinks", [
        buyer as `0x${string}`,
        agent as `0x${string}`,
      ]);
      return { perTxCap: v[0], dailyCap: v[1], spentToday: v[2], dayId: v[3], expiry: v[4], revoked: v[5] };
    },
    enabled: Boolean(buyer) && Boolean(agent) && QOREPAY_DEPLOYED,
  });
}

export function useDispute(invoiceId: bigint | undefined) {
  return useQuery({
    queryKey: ["qorepay-dispute", invoiceId?.toString()],
    queryFn: async (): Promise<DisputeState | null> => {
      if (!QOREPAY_DEPLOYED || invoiceId === undefined) return null;
      const v = await read<[string, string, string, boolean, bigint, boolean, string, bigint, string, boolean]>(
        "disputes",
        [invoiceId],
      );
      return {
        opener: v[0], evidenceNote: v[1], firstJudge: v[2], firstRulingRelease: v[3],
        rulingAt: v[4], appealed: v[5], appellant: v[6], appealBond: v[7],
        appealJudge: v[8], resolved: v[9],
      };
    },
    enabled: invoiceId !== undefined && QOREPAY_DEPLOYED,
  });
}

export function useBuyerBalance(address: string | undefined) {
  return useQuery({
    queryKey: ["qorepay-balance", address],
    queryFn: async (): Promise<bigint> => {
      if (!QOREPAY_DEPLOYED || !address) return 0n;
      return read<bigint>("balances", [address as `0x${string}`]);
    },
    enabled: Boolean(address) && QOREPAY_DEPLOYED,
    refetchInterval: 15_000,
  });
}

/** Re-read a query on an interval while the tab is visible (cheap polling). */
export function useNow(intervalMs = 1000) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), intervalMs);
    return () => clearInterval(t);
  }, [intervalMs]);
  return now;
}
