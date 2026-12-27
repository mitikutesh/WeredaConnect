import { defineConfig, devices } from "@playwright/test";

const WEBAPP_URL =
  process.env.WEBAPP_URL || "https://dev-app.weredaconnect.com";
const ADMIN_URL =
  process.env.ADMIN_URL || "https://dev-admin.weredaconnect.com";

// The Lite simulation (WC-281, e2e/lite/README.md) runs only when LITE_E2E is
// set (`npm run test:lite`), so the webapp and admin projects, and a plain
// `npx playwright test`, behave exactly as before. It drives two local web
// builds against an in-process fake API (helpers/lite-fake-api.ts) and never
// talks to a real host.
const LITE_E2E = !!process.env.LITE_E2E;
const LITE_WEB_DIR = process.env.LITE_WEB_DIR || "../mobile/build/web-lite";
const FULL_WEB_DIR = process.env.FULL_WEB_DIR || "../mobile/build/web-full";

export default defineConfig({
  testDir: ".",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  workers: process.env.CI ? 1 : undefined,
  reporter: [["html", { open: "never" }], ["list"]],
  timeout: 60_000,

  projects: [
    {
      name: "webapp",
      testDir: "./webapp",
      use: {
        ...devices["Desktop Chrome"],
        baseURL: WEBAPP_URL,
        screenshot: "only-on-failure",
      },
    },
    {
      name: "admin",
      testDir: "./admin",
      use: {
        ...devices["Desktop Chrome"],
        baseURL: ADMIN_URL,
        screenshot: "only-on-failure",
      },
    },
    ...(LITE_E2E
      ? [
          {
            name: "lite",
            testDir: "./lite",
            timeout: 240_000,
            use: {
              ...devices["Desktop Chrome"],
              baseURL: "http://localhost:8080",
              // Phone-sized; specs grow it where the bottom bar covers rows.
              viewport: { width: 390, height: 844 },
              // A service worker would fetch around the fake API's routes.
              serviceWorkers: "block" as const,
              screenshot: "only-on-failure" as const,
            },
          },
        ]
      : []),
  ],

  ...(LITE_E2E
    ? {
        webServer: [
          {
            command: `node helpers/spa-server.cjs "${LITE_WEB_DIR}" 8080`,
            url: "http://localhost:8080/index.html",
            reuseExistingServer: true,
          },
          {
            command: `node helpers/spa-server.cjs "${FULL_WEB_DIR}" 8081`,
            url: "http://localhost:8081/index.html",
            reuseExistingServer: true,
          },
        ],
      }
    : {}),
});
