// Small formatting helpers shared by the QorePay pages.
import { formatEther, hexToString, stringToHex } from "viem";

/** Invoice status enum in QorePay.sol: Pending, Paid, Released, Refunded, Disputed, Expired. */
export const INVOICE_STATUS = [
  "Pending",
  "Paid — in escrow",
  "Released",
  "Refunded",
  "Disputed",
  "Expired",
] as const;

export function statusLabel(status: number): string {
  return INVOICE_STATUS[status] ?? `Unknown (${status})`;
}

export function formatQor(wei: bigint): string {
  return `${formatEther(wei)} QOR`;
}

export function shortAddress(address: string): string {
  if (address.length <= 13) return address;
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

export function formatTs(ts: bigint | number): string {
  const n = typeof ts === "bigint" ? Number(ts) : ts;
  if (!n) return "—";
  return new Date(n * 1000).toLocaleString();
}

/** Encode a category string ("bills", "goods", …) as bytes32 for the contract. */
export function categoryToBytes32(category: string): `0x${string}` {
  return stringToHex(category.trim() || "general", { size: 32 });
}

export function bytes32ToCategory(bytes: `0x${string}`): string {
  try {
    return hexToString(bytes).replace(/\0+$/, "") || "general";
  } catch {
    return bytes;
  }
}

/** Today's UTC day id, matching the contract's `block.timestamp / 1 days`. */
export function todayDayId(): bigint {
  return BigInt(Math.floor(Date.now() / 1000 / 86400));
}
