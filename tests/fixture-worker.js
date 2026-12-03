import { runCase } from "./browser_tests.js";

self.addEventListener("message", async ({ data }) => {
  try {
    if (data.handle) {
      const handle = data.handle;
      if (!(handle instanceof FileSystemHandle)) throw new Error("Expected a native worker handle");
      self.postMessage({ handle });
      return;
    }
    self.postMessage({ result: await runCase(data) });
  } catch (error) {
    self.postMessage({ error: String(error) });
  }
});
