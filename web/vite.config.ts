import { readFileSync } from "node:fs";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig({
  plugins: [
    react(),
    tailwindcss(),
    {
      name: "local-dex-deployment",
      configureServer(server) {
        const file = process.env.DEMO_DEPLOYMENT_FILE;
        server.middlewares.use("/deployment.json", (_request, response, next) => {
          if (!file) return next();
          response.setHeader("Content-Type", "application/json");
          response.setHeader("Cache-Control", "no-store");
          response.end(readFileSync(file, "utf8"));
        });
      },
    },
  ],
  build: {
    rollupOptions: { output: { manualChunks: { ethers: ["ethers"] } } },
  },
  server: {
    host: "127.0.0.1",
    strictPort: true,
    // Windows-side edits to WSL's mounted drives do not reliably emit Linux watch events.
    watch: process.platform === "linux" && /^\/mnt\/[a-z]\//i.test(process.cwd())
      ? { usePolling: true, interval: 300 }
      : undefined,
    proxy: {
      "/anvil": {
        target: process.env.ANVIL_RPC_URL ?? "http://127.0.0.1:8545",
        rewrite: (path) => path.replace(/^\/anvil/, "") || "/",
      },
    },
  },
});
