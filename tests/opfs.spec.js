import { statfs } from "node:fs/promises";
import { tmpdir } from "node:os";
import { test as base, expect } from "@playwright/test";

const test = base.extend({
  context: async ({ context, browserName, playwright }, use, testInfo) => {
    if (browserName !== "webkit") {
      await use(context);
      return;
    }
    // OPFS in the Linux WebKit build requires a disk-backed browser context.
    const storageContext = await playwright.webkit.launchPersistentContext("", {
      baseURL: testInfo.project.use.baseURL,
    });
    try {
      await use(storageContext);
    } finally {
      await storageContext.close();
    }
  },
});

async function runCase(page, name, worker = false) {
  await page.goto("/subpath/fixture.html");
  if (!worker) return page.evaluate(async (operation) => {
    const { runCase } = await import("/subpath/browser_tests.js");
    return runCase(operation).catch(error => { throw new Error(String(error)); });
  }, name);
  return page.evaluate(operation => new Promise((resolve, reject) => {
    const worker = new Worker("./fixture-worker.js", { type: "module" });
    worker.addEventListener("message", ({ data }) => {
      worker.terminate();
      if (data.error) reject(new Error(data.error));
      else resolve(data.result);
    }, { once: true });
    worker.addEventListener("error", event => {
      worker.terminate();
      reject(new Error(`Worker failed to start: ${event.message}`));
    }, { once: true });
    worker.postMessage(operation);
  }), name);
}

function checkOutcome(outcome, optionalOutcome) {
  if (outcome !== "ok") console.log(outcome);
  if (optionalOutcome && outcome.startsWith(optionalOutcome)) test.skip(true, outcome);
  expect(outcome).toMatch(/^ok(?:$|: )/);
}

for (const name of ["directory", "interop", "clear-root", "remove-extension", "writable", "queue", "model", "cancel-writable", "cancel-scope"]) {
  test(`Window: ${name}`, async ({ page }) => checkOutcome(await runCase(page, name)));
}
for (const name of ["sync", "detached-buffer", "cancel-sync"]) {
  test(`Dedicated Worker: ${name}`, async ({ page }) => checkOutcome(await runCase(page, name, true)));
}
for (const [name, unavailable] of [
  ["read-only", "unsupported: read-only"],
  ["unsafe", "unsupported: readwrite-unsafe"],
]) {
  test(`Dedicated Worker: ${name}`, async ({ page }) => {
    checkOutcome(await runCase(page, name, true), unavailable);
  });
}

test("large positioned write and cleanup", async ({ playwright, browserName }, testInfo) => {
  test.setTimeout(120_000);
  const disk = await statfs(tmpdir());
  test.skip(disk.bavail * disk.bsize < 3 * 2 ** 30, "capacity: less than 3 GiB host disk available");
  // Use a fresh disk-backed profile for the >2 GiB storage exercise.
  const context = await playwright[browserName].launchPersistentContext("", {
    ...testInfo.project.use.launchOptions,
    baseURL: testInfo.project.use.baseURL,
  });
  try {
    checkOutcome(await runCase(context.pages()[0] ?? await context.newPage(), "large"), "capacity:");
  } finally {
    await context.close();
  }
});

test("static demo under a subpath at 360 px and after reload", async ({ page }) => {
  test.setTimeout(60_000);
  await page.setViewportSize({ width: 360, height: 780 });
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("response", response => { if (response.status() >= 400) errors.push(response.url()); });
  await page.goto("/subpath/");
  await expect(page.getByText("Directory and storage totals refreshed.")).toBeVisible();
  await page.getByLabel("Path", { exact: true }).fill("notes");
  await page.getByRole("button", { name: "Create folder" }).click();
  await expect(page.getByRole("button", { name: "notes/" })).toBeVisible();
  const input = page.getByLabel("Path", { exact: true });
  await input.fill("notes/example.txt");
  await page.getByRole("button", { name: "Create file" }).click();
  await expect(page.getByRole("button", { name: "notes/example.txt", exact: true })).toBeVisible();

  const writable = await page.evaluate(() =>
    typeof globalThis.FileSystemFileHandle?.prototype.createWritable === "function");
  expect(writable, "Writable streams are required").toBe(true);
  const data = Buffer.alloc(2 ** 20 + 3, 0x61);
  data.set([0, 0xff, 0x62], 2 ** 20);
  await page.getByLabel("Upload a file").setInputFiles({
    name: "example.txt", mimeType: "application/octet-stream", buffer: data,
  });
  await page.getByRole("button", { name: "Upload to path" }).click();
  await expect(page.getByText("Uploaded notes/example.txt.")).toBeVisible();
  await page.getByLabel("Bytes to read").fill("4");
  await page.getByLabel("Bytes to read").press("Enter");
  await expect(page.locator("#preview")).toHaveText("aaaa");
  await page.getByLabel("Byte offset").fill(String(2 ** 20));
  await page.getByLabel("Preview format").selectOption("hex");
  await page.getByRole("button", { name: "Read range" }).click();
  await expect(page.locator("#preview")).toHaveText("00 ff 62");
  await page.getByLabel("Text to write").fill("Z");
  await page.getByRole("button", { name: "Write at offset" }).click();
  await expect(page.getByText("Wrote notes/example.txt.")).toBeVisible();
  await page.getByRole("button", { name: "Save reload check" }).click();
  await expect(page.locator("#preview")).toHaveText("5a ff 62");
  await page.reload();
  await expect(page.getByText("Reload check passed for notes/example.txt at byte 1048576.")).toBeVisible();
  await expect(page.getByRole("button", { name: "notes/example.txt", exact: true })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(360);
  await input.fill("notes/");
  page.once("dialog", dialog => dialog.accept());
  await page.getByRole("button", { name: "Delete path…" }).click();
  await expect(page.getByText("No files yet.")).toBeVisible();

  await page.evaluate(async () => {
    const { command } = await import("/subpath/demo.js");
    await command("create", "refresh-check.txt");
  });
  const refresh = page.getByRole("button", { name: "Refresh", exact: true });
  await refresh.press("Enter");
  await expect(page.getByRole("button", { name: "refresh-check.txt" })).toBeVisible();
  await page.getByRole("button", { name: "Run benchmark" }).click();
  await expect(page.getByText(/benchmark complete/i)).toBeVisible({ timeout: 30_000 });
  await expect(page.getByRole("heading", { name: "random · async" })).toBeVisible();
  expect(errors).toEqual([]);
});

async function benchmark(page, bytes, pageSize) {
  await page.goto("/subpath/fixture.html");
  return page.evaluate(({ bytes, pageSize }) => new Promise((resolve, reject) => {
    const worker = new Worker("./worker.js", { type: "module" });
    worker.addEventListener("message", ({ data }) => {
      worker.terminate();
      if (data.error) reject(new Error(data.error));
      else resolve(data.result);
    }, { once: true });
    worker.addEventListener("error", event => {
      worker.terminate();
      reject(new Error(event.message));
    }, { once: true });
    worker.postMessage({ id: 1, operation: "benchmark", bytes, pageSize });
  }), { bytes, pageSize });
}

test("benchmark and page storage byte verification", async ({ page, browser, browserName }, testInfo) => {
  test.setTimeout(120_000);
  await page.goto("/subpath/fixture.html");
  const writable = await page.evaluate(() =>
    typeof globalThis.FileSystemFileHandle?.prototype.createWritable === "function");
  expect(writable, "Writable streams are required").toBe(true);
  const measured = await benchmark(page, 8 * 2 ** 20, 64 * 1024);
  expect(measured.warmups).toBe(1);
  expect(measured.samples).toBe(3);
  expect(measured.syncSupported).toBe(true);
  expect(measured.cases).toHaveLength(6);
  // Smaller data set exercises the other page sizes without repeating the full benchmark.
  for (const pageSize of [4 * 1024, 16 * 1024]) {
    const result = await benchmark(page, 256 * 1024, pageSize);
    expect(result.syncSupported).toBe(true);
    expect(result.cases).toHaveLength(6);
  }
  const report = { browser: browserName, version: browser.version(), headless: true, ...measured };
  await testInfo.attach("benchmark", { body: JSON.stringify(report, null, 2), contentType: "application/json" });
  console.log(`BENCHMARK ${JSON.stringify(report)}`);
});
