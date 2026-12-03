import { benchmark, workerCapability } from "./demo.js";

self.addEventListener("message", async ({ data }) => {
  try {
    const result = data.operation === "capability"
      ? await workerCapability()
      : JSON.parse(await benchmark(data.bytes, data.pageSize));
    self.postMessage({ id: data.id, result });
  } catch (error) {
    self.postMessage({ id: data.id, error: String(error) });
  }
});
