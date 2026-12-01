// QorePay configuration — QoreChain testnet (qorechain-diana) ONLY.
// No mainnet anywhere in this app.
import { QOREPAY_ABI } from "./abi.js";

export const QOREPAY_ABI_EXPORT = QOREPAY_ABI;

/** QoreChain testnet (Cosmos) chain id. */
export const QORE_CHAIN_ID = "qorechain-diana";
/** QoreChain EVM chain id (testnet). */
export const EVM_CHAIN_ID = 9800;
export const EVM_RPC_URL = "https://evm-testnet.qore.host";
export const REST_URL = "https://api-testnet.qore.host";
export const EXPLORER_URL = "https://explore.qore.network";
export const FAUCET_URL = "https://dashboard.qorechain.io/faucet";

/** Zero address = "not deployed yet" placeholder. */
export const ZERO_ADDRESS =
  "0x0000000000000000000000000000000000000000" as const;

/**
 * QorePay contract address, from the environment.
 * Set NEXT_PUBLIC_QOREPAY_ADDRESS (or VITE_QOREPAY_ADDRESS) in .env once the
 * contract is deployed on the diana testnet. Until then the app runs in a
 * clearly-marked "not deployed yet" state: reads are skipped and every write
 * button explains that deployment is pending.
 */
export const QOREPAY_ADDRESS = (
  (import.meta.env.NEXT_PUBLIC_QOREPAY_ADDRESS as string | undefined) ??
  (import.meta.env.VITE_QOREPAY_ADDRESS as string | undefined) ??
  ZERO_ADDRESS
) as `0x${string}`;

export const QOREPAY_DEPLOYED =
  QOREPAY_ADDRESS.toLowerCase() !== ZERO_ADDRESS.toLowerCase();

export function explorerTxUrl(hash: string): string {
  return `${EXPLORER_URL}/tx/${hash}`;
}

export function explorerAddressUrl(address: string): string {
  return `${EXPLORER_URL}/address/${address}`;
}
