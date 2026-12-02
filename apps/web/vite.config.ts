import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// The public REST APIs send no CORS headers, so the browser reaches them
// through the dev (and preview) server: /lcd-testnet and /lcd-mainnet are
// forwarded to each network's REST endpoint (see REST_PROXY in src/App.tsx).
// In production, serve the app behind a proxy that does the same.
const rest = (target: string) => ({
  target,
  changeOrigin: true,
  rewrite: (p: string) => p.replace(/^\/lcd-(testnet|mainnet)/, ""),
});
const proxy = {
  "/lcd-testnet": rest("https://api-testnet.qore.host"),
  "/lcd-mainnet": rest("https://api.qore.host"),
};

export default defineConfig({
  // Relative asset paths so the same build works at a domain root (Vercel)
  // and under a project subpath (GitHub Pages: /qorepay/).
  base: "./",
  plugins: [react()],
  // QorePay: the contract address is read from NEXT_PUBLIC_QOREPAY_ADDRESS
  // (task spec) as well as the Vite-native VITE_QOREPAY_ADDRESS.
  envPrefix: ["VITE_", "NEXT_PUBLIC_"],
  server: { port: 5173, proxy },
  preview: { proxy },
});
