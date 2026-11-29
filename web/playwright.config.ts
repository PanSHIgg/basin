import { defineConfig } from "@playwright/test";

const port = process.env.DEMO_TEST_WEB_PORT ?? "15173";
const url = `http://127.0.0.1:${port}`;

export default defineConfig({
  testDir: "./e2e",
  workers: 1,
  timeout: 60_000,
  use: {
    baseURL: url,
    viewport: { width: 1440, height: 900 },
    launchOptions: { executablePath: process.env.PLAYWRIGHT_CHROME },
    trace: "retain-on-failure",
  },
  webServer: {
    command: "bash ../script/demo-local.sh",
    url,
    timeout: 120_000,
    reuseExistingServer: false,
    env: { ANVIL_PORT: process.env.DEMO_TEST_ANVIL_PORT ?? "18545", DEMO_WEB_PORT: port },
  },
});
