import { expect, test } from "@playwright/test";
import type { Page } from "@playwright/test";

let snapshotId = "";
test.beforeEach(async ({ page }) => {
  const response = await page.request.post("/anvil", {
    data: { jsonrpc: "2.0", id: 1, method: "evm_snapshot", params: [] },
  });
  snapshotId = (await response.json()).result;
});
test.afterEach(async ({ page }) => {
  await page.request.post("/anvil", {
    data: { jsonrpc: "2.0", id: 2, method: "evm_revert", params: [snapshotId] },
  });
});

async function useAnvilWallet(page: Page) {
  await page.addInitScript(() => {
    const account = "0x70997970C51812dc3A010C7d01b50e0d17dc79C8";
    let id = 0;
    Object.defineProperty(window, "ethereum", {
      value: {
        async request({ method, params }: { method: string; params?: unknown[] }) {
          if (method === "eth_accounts" || method === "eth_requestAccounts") return [account];
          if (method === "eth_chainId") return "0x7a69";
          if (method === "wallet_switchEthereumChain" || method === "wallet_addEthereumChain") return null;
          const response = await fetch("/anvil", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ jsonrpc: "2.0", id: ++id, method, params: params ?? [] }),
          });
          const result = await response.json();
          if (result.error) throw Object.assign(new Error(result.error.message), { code: result.error.code });
          return result.result;
        },
        on() {},
        removeListener() {},
      },
    });
  });
}

test("one wallet can use both pools through the same router", async ({ page }, testInfo) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await useAnvilWallet(page);
  await page.goto("/");
  await expect(page.getByTestId("reserve-0")).toHaveText("100", { timeout: 15_000 });
  await expect(page.getByTestId("reserve-1")).toHaveText("4,000");
  await expect(page.locator("#buy")).toHaveText("39.486321");
  await page.screenshot({ path: testInfo.outputPath("desktop.png"), fullPage: true, animations: "disabled" });

  await page.getByRole("banner").getByRole("button", { name: "Connect", exact: true }).click();
  await page.getByRole("button", { name: /Browser wallet/ }).click();
  await expect(page.getByRole("button", { name: "Manage wallet" })).toBeVisible();

  await page.getByRole("button", { name: "Claim MockUSD", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("MockUSD claimed", { exact: true })).toBeVisible();
  await page.getByLabel("ETH amount", { exact: true }).fill("5");
  await page.getByRole("button", { name: "Wrap", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("Wrap confirmed", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Swap WMON", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("Swap confirmed", { exact: true })).toBeVisible();
  await expect(page.getByTestId("reserve-0")).toHaveText("101");

  await page.getByRole("button", { name: "Pool", exact: true }).click();
  await page.getByLabel("WMON maximum", { exact: true }).fill("1");
  await page.getByLabel("MockUSD maximum", { exact: true }).fill("40");
  await page.getByRole("button", { name: "Add liquidity", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("Liquidity added", { exact: true })).toBeVisible();
  await expect(page.getByTestId("reserve-0")).toHaveText("102");

  await page.getByRole("button", { name: "Remove", exact: true }).click();
  await page.getByRole("button", { name: "Max LP" }).click();
  await page.getByRole("button", { name: "Remove liquidity", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("Liquidity removed", { exact: true })).toBeVisible();
  await expect(page.getByTestId("reserve-0")).toHaveText("101");

  await page.getByRole("button", { name: "Swap", exact: true }).click();
  await page.getByLabel("ETH amount", { exact: true }).fill("1");
  await page.getByRole("button", { name: "Unwrap", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("Unwrap confirmed", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "TokenA / TokenB", exact: true }).click();
  await expect(page.getByTestId("reserve-0")).toHaveText("100");
  await expect(page.getByTestId("reserve-1")).toHaveText("1,000");
  await page.getByRole("button", { name: "Claim TokenA", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("TokenA claimed", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Claim TokenB", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("TokenB claimed", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Swap TokenA", exact: true }).click();
  await expect(page.locator(".receipt-copy").getByText("Swap confirmed", { exact: true })).toBeVisible();
  await expect(page.getByTestId("reserve-0")).toHaveText("101");
  expect(errors).toEqual([]);
});

test.describe("narrow touch viewport", () => {
  test.use({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });

  test("fits the trade form and market switcher", async ({ page }, testInfo) => {
    await page.goto("/");
    await expect(page.getByText("Live", { exact: true })).toBeVisible({ timeout: 15_000 });
    const dimensions = await page.evaluate(() => [document.documentElement.scrollWidth, window.innerWidth]);
    expect(dimensions[0]).toBeLessThanOrEqual(dimensions[1]);
    const amount = page.getByLabel("Sell", { exact: true });
    expect(await amount.evaluate((input) => parseFloat(getComputedStyle(input).fontSize))).toBeGreaterThanOrEqual(16);
    await expect(page.locator("#buy")).toHaveText(/^\d+\.\d+$/);
    await page.getByRole("button", { name: "TokenA / TokenB", exact: true }).tap();
    await expect(page.getByTestId("reserve-1")).toHaveText("1,000");
    await page.screenshot({ path: testInfo.outputPath("mobile.png"), fullPage: true, animations: "disabled" });
  });
});
