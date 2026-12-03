import { command, read, writeAt, upload } from "./demo.js";

const byId = (id) => document.getElementById(id);
const buttons = [...document.querySelectorAll("[data-action]")];
const controls = [...buttons, document.querySelector('#file-form button[type="submit"]')];
const storageKey = "moonbit-opfs-demo:reload-check";
const encoder = new TextEncoder();
const decoder = new TextDecoder();
let previewBytes;
let pending = false;
let worker;
let nextRequest = 0;

const send = async (operation, path = "") => JSON.parse(await command(operation, path));
const report = (message) => { byId("status").textContent = message; };
const formatSize = (bytes) => bytes === null
  ? "Unavailable"
  : `${new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 }).format(bytes / 2 ** 20)} MiB`;

function askWorker(operation, details = {}) {
  worker ??= new Worker(new URL("./worker.js", import.meta.url), { type: "module" });
  const id = ++nextRequest;
  return new Promise((resolve, reject) => {
    function clear() {
      worker.removeEventListener("message", onMessage);
      worker.removeEventListener("error", onError);
    }
    function onMessage({ data }) {
      if (data.id !== id) return;
      clear();
      if (data.error) reject(new Error(data.error));
      else resolve(data.result);
    }
    function onError(event) {
      clear();
      reject(new Error(event.message || "Could not start the storage Worker"));
    }
    worker.addEventListener("message", onMessage);
    worker.addEventListener("error", onError);
    worker.postMessage({ id, operation, ...details });
  });
}

async function showStorage() {
  const data = await send("status");
  byId("availability").textContent = data.availability;
  byId("usage").textContent = formatSize(data.usage);
  byId("quota").textContent = formatSize(data.quota);
  byId("persistence").textContent = data.persisted === null
    ? "Unavailable" : data.persisted ? "Granted" : "Best effort";
}

async function showTree() {
  const rows = await send("tree");
  rows.sort((a, b) => a.path.localeCompare(b.path));
  const list = byId("tree");
  list.replaceChildren();
  const folders = new Map([["", list]]);
  for (const row of rows) {
    if (row.kind === "directory") {
      const children = document.createElement("ul");
      children.className = "tree-children";
      folders.set(row.path, children);
    }
  }
  for (const row of rows) {
    const item = document.createElement("li");
    const button = document.createElement("button");
    const slash = row.path.lastIndexOf("/");
    const parentPath = slash < 0 ? "" : row.path.slice(0, slash);
    const suffix = row.kind === "directory" ? "/" : "";
    button.type = "button";
    button.className = "tree-entry";
    button.textContent = row.path.slice(slash + 1) + suffix;
    button.setAttribute("aria-label", row.path + suffix);
    button.addEventListener("click", () => {
      byId("path").value = row.path;
      byId("path").focus();
    });
    item.append(button);
    if (row.kind === "directory") item.append(folders.get(row.path));
    folders.get(parentPath).append(item);
  }
  byId("empty-tree").textContent = rows.length === 0 ? "No files yet." : "";
  byId("empty-tree").hidden = rows.length > 0;
}

function showPreview() {
  if (!previewBytes) return;
  const output = byId("preview");
  if (previewBytes.length === 0) {
    output.textContent = "No bytes in this range.";
  } else if (byId("format").value === "hex") {
    const rows = [];
    for (let i = 0; i < previewBytes.length; i += 16) {
      rows.push(Array.from(previewBytes.subarray(i, i + 16), byte => byte.toString(16).padStart(2, "0")).join(" "));
    }
    output.textContent = rows.join("\n");
  } else {
    output.textContent = decoder.decode(previewBytes);
  }
}

function field(id) {
  const input = byId(id);
  if (!input.reportValidity()) return null;
  return input.value;
}

async function readPreview(path) {
  const offset = field("offset");
  const count = field("length");
  if (offset === null || count === null) return null;
  previewBytes = await read(path, offset, Number(count));
  showPreview();
  report(`Read ${previewBytes.length} bytes.`);
  return { path, offset, length: Number(count) };
}

async function digest(bytes) {
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)), byte =>
    byte.toString(16).padStart(2, "0")).join("");
}

async function verifySavedRange() {
  const saved = JSON.parse(localStorage.getItem(storageKey));
  if (!saved) return;
  const bytes = await read(saved.path, saved.offset, saved.length);
  const matches = await digest(bytes) === saved.digest;
  byId("verification").textContent = matches
    ? `Reload check passed for ${saved.path} at byte ${saved.offset}.`
    : `Reload check failed: the saved range in ${saved.path} changed.`;
}

function metric(list, label, value, unit) {
  const item = document.createElement("div");
  const title = document.createElement("dt");
  title.textContent = label;
  const number = document.createElement("dd");
  number.textContent = value === null ? "—" : `${value.toFixed(2)} ${unit}`;
  item.append(title, number);
  list.append(item);
}

async function showBenchmark() {
  const status = byId("benchmark-status");
  status.textContent = "Running and verifying benchmark…";
  byId("benchmark-results").replaceChildren();
  try {
    const results = await askWorker("benchmark", { bytes: 8 * 2 ** 20, pageSize: Number(byId("page-size").value) });
    const output = byId("benchmark-results");
    for (const sample of results.cases) {
      const card = document.createElement("article");
      const heading = document.createElement("h3");
      heading.textContent = `${sample.operationOrder} · ${sample.strategy}`;
      const list = document.createElement("dl");
      metric(list, "Write", sample.writeMs, "ms");
      metric(list, "Read", sample.readMs, "ms");
      metric(list, "Write rate", sample.writeMiBs, "MiB/s");
      metric(list, "Read rate", sample.readMiBs, "MiB/s");
      metric(list, "Flush", sample.flushMs, "ms");
      metric(list, "Close", sample.closeMs, "ms");
      card.append(heading, list);
      output.append(card);
    }
    status.textContent = results.syncSupported
      ? "Benchmark complete. File contents verified."
      : "Asynchronous benchmark complete. Worker sync access is unavailable.";
  } catch (error) {
    status.textContent = String(error);
  }
}

async function action(operation) {
  if (operation === "benchmark") return showBenchmark();
  if (operation === "refresh") {
    report("Refreshing directory and storage totals…");
    await showStorage();
    await showTree();
    report("Directory and storage totals refreshed.");
    return;
  }
  if (operation === "persist") {
    const granted = await send("persist");
    await showStorage();
    report(granted ? "Persistence granted." : "The browser declined persistence.");
    return;
  }

  const path = field("path");
  if (path === null) return;
  if (operation === "read") {
    await readPreview(path);
    return;
  }
  if (operation === "remember") {
    const range = await readPreview(path);
    if (range) {
      localStorage.setItem(storageKey, JSON.stringify({ ...range, digest: await digest(previewBytes) }));
      byId("verification").textContent = "Range saved. Reload this page to compare its contents.";
    }
    return;
  }
  if (operation === "upload") {
    const file = byId("upload-file").files[0];
    if (!file) { report("Choose a file to upload."); return; }
    report(`Uploading ${path}…`);
    await upload(path, file);
  } else if (operation === "write") {
    const offset = field("offset");
    if (offset === null) return;
    await writeAt(path, offset, encoder.encode(byId("content").value));
  } else {
    if (operation === "delete" && !window.confirm(`Delete “${path}” and its contents?`)) return;
    await send(operation, path);
  }
  await showTree();
  await showStorage();
  const completed = { upload: "Uploaded", write: "Wrote", delete: "Removed" };
  report(`${completed[operation] ?? "Saved"} ${path}.`);
}

async function run(operation) {
  if (pending) return;
  pending = true;
  controls.forEach(button => { button.disabled = true; });
  try {
    await action(operation);
  } catch (error) {
    report(String(error));
  } finally {
    pending = false;
    controls.forEach(button => { button.disabled = false; });
  }
}

buttons.forEach(button => button.addEventListener("click", () => run(button.dataset.action)));
byId("file-form").addEventListener("submit", event => { event.preventDefault(); run("read"); });
byId("format").addEventListener("change", showPreview);

await run("refresh");
verifySavedRange().catch(error => {
  byId("verification").textContent = `Reload check could not read the saved range. ${error}`;
});
askWorker("capability").then(available => {
  byId("sync-status").textContent = available ? "Available" : "Unavailable";
}).catch(error => {
  byId("sync-status").textContent = String(error);
});
