import { runCase } from "./browser_tests.js";

self.addEventListener("message", async ({ data }) => {
  try {
    self.postMessage({ result: await runCase(data) });
  } catch (error) {
    self.postMessage({ error: String(error) });
  }
});
