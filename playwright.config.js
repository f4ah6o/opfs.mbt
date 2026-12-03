import { defineConfig } from "@playwright/test";

export default defineConfig({
  testDir: "./tests",
  workers: 1,
  timeout: 30_000,
  reporter: "list",
  use: { baseURL: "http://127.0.0.1:4173" },
  projects: ["chromium", "firefox", "webkit"].map(browserName => ({
    name: browserName,
    use: {
      browserName,
      // Resolve Firefox’s native persistence prompt as a denial in headless tests.
      ...(browserName === "firefox" && {
        launchOptions: { firefoxUserPrefs: {
          "dom.storageManager.prompt.testing": true,
          "dom.storageManager.prompt.testing.allow": false,
        } },
      }),
    },
  })),
  webServer: {
    command: "python3 -m http.server 4173 --bind 127.0.0.1 --directory _build/browser-site",
    url: "http://127.0.0.1:4173/subpath/fixture.html",
  },
});
