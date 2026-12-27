/**
 * Fixtures for the Lite simulation specs (e2e/lite).
 *
 * Each test gets its own LiteFakeApi. `openAs` opens one browser context per
 * user, all routed to that one fake, so the three users share state inside a
 * test and tests stay independent of each other.
 */
import { test as base, expect, type BrowserContext, type Page } from "@playwright/test";
import * as fs from "fs";
import * as path from "path";
import { LiteFakeApi, type FakeMode, type FakeUser } from "./lite-fake-api";
import { enableSemantics, screenText, waitForText } from "./flutter-semantics";

/** The Lite build (LITE=true) and the full build, as playwright.config.ts serves them. */
export const LITE_APP = "http://localhost:8080";
export const FULL_APP = "http://localhost:8081";

export const SIM_DIR = path.join(__dirname, "..", "persona-sim", "2026-12-25-lite");
export const SHOTS_DIR = path.join(SIM_DIR, "screenshots");

export const PHONE = { width: 390, height: 844 };
/** Taller than a phone: at 844 the bottom bar covers the lower rows. */
export const TALL = { width: 390, height: 1400 };

export interface OpenOptions {
  app?: string;
  viewport?: { width: number; height: number };
  /** Where to go after signing in. */
  path?: string;
  /** Grants the browser location (the listing form then needs no picked place). */
  geolocation?: { latitude: number; longitude: number };
}

interface LiteFixtures {
  fakeMode: FakeMode;
  fake: LiteFakeApi;
  /** A page signed in as `user` (through the app's test seam), or signed out for null. */
  openAs: (user: FakeUser | null, opts?: OpenOptions) => Promise<Page>;
}

export const test = base.extend<LiteFixtures>({
  fakeMode: ["lite", { option: true }],

  fake: async ({ fakeMode }, use, testInfo) => {
    const fake = new LiteFakeApi(fakeMode);
    await use(fake);
    // Every call the app made, next to the failure screenshot.
    const logFile = testInfo.outputPath("api-log.json");
    fs.mkdirSync(path.dirname(logFile), { recursive: true });
    fs.writeFileSync(logFile, JSON.stringify(fake.log, null, 1));
    await testInfo.attach("api-log.json", {
      path: logFile,
      contentType: "application/json",
    });
    // Nothing may leave localhost.
    expect(fake.leaks, "requests that tried to leave localhost").toEqual([]);
    // The Lite app must not call a route the Lite server does not have
    // (escrow, Telebirr, Fayda, the admin money routes) or one the fake does
    // not know. A spec that expects such a call names it in
    // `fake.expectedUnhandled` and asserts on it itself. The full-mode fake
    // (journey 14) is not a complete full server, so it is not held to this.
    if (fake.mode === "lite") {
      const unexpected = fake.unhandled.filter(
        (call) => !fake.expectedUnhandled.some((expected) => expected.test(call)),
      );
      expect(
        unexpected,
        "calls to a route the Lite server does not have",
      ).toEqual([]);
    }
  },

  openAs: async ({ browser, fake }, use) => {
    const contexts: BrowserContext[] = [];
    await use(async (user, opts = {}) => {
      const app = opts.app ?? LITE_APP;
      const context = await browser.newContext({
        viewport: opts.viewport ?? PHONE,
        serviceWorkers: "block",
        baseURL: app,
        ...(opts.geolocation
          ? { geolocation: opts.geolocation, permissions: ["geolocation"] }
          : {}),
      });
      contexts.push(context);
      // Records what the app asks the browser to open (a `tel:` link), since
      // a headless browser has no dialler to show.
      await context.addInitScript(() => {
        const w = window as unknown as { __opened: string[] };
        w.__opened = [];
        const realOpen = window.open.bind(window);
        window.open = (url?: string | URL, ...rest: unknown[]) => {
          const target = String(url ?? "");
          w.__opened.push(target);
          if (/^(tel|sms|mailto):/.test(target)) return null;
          return (realOpen as (...a: unknown[]) => Window | null)(url, ...rest);
        };
        document.addEventListener(
          "click",
          (e) => {
            const a = (e.target as Element | null)?.closest?.("a[href]");
            if (a) w.__opened.push(a.getAttribute("href") ?? "");
          },
          true,
        );
      });
      await fake.attach(context, [app]);
      const page = await context.newPage();
      await page.goto(`${app}/login`);
      await page.waitForSelector("flutter-view", { timeout: 60_000 });
      if (user) {
        await seedSession(page, fake, user);
      }
      await enableSemantics(page);
      if (opts.path) {
        await goTo(page, opts.path);
      }
      return page;
    });
    for (const context of contexts) await context.close();
  },
});

export { expect };

/**
 * Signs `user` in through `window.__seedAuth`, the app's non-production test
 * seam (see e2e/helpers/auth.ts seedAuth), with a session issued by the fake.
 */
export async function seedSession(
  page: Page,
  fake: LiteFakeApi,
  user: FakeUser,
): Promise<void> {
  await expect(async () => {
    const ready = await page.evaluate(
      () =>
        typeof (window as unknown as { __seedAuth?: unknown }).__seedAuth ===
        "function",
    );
    expect(ready, "window.__seedAuth is not registered yet").toBe(true);
  }).toPass({ timeout: 60_000, intervals: [500] });
  await page.evaluate(
    (payload) =>
      (
        window as unknown as { __seedAuth: (json: string) => Promise<void> }
      ).__seedAuth(payload),
    JSON.stringify(fake.session(user)),
  );
  await page.waitForURL((url) => !url.pathname.includes("/login"), {
    timeout: 30_000,
  });
}

/**
 * In-app navigation to a route without a page reload (a reload would drop the
 * web build's in-memory state): go_router follows a history push.
 */
export async function goTo(page: Page, route: string): Promise<void> {
  await page.evaluate((r) => {
    window.history.pushState({}, "", r);
    window.dispatchEvent(new PopStateEvent("popstate", { state: {} }));
  }, route);
  await page.waitForTimeout(1200);
  await enableSemantics(page);
}

/** The URLs the app asked the browser to open so far (see the init script in openAs). */
export async function openedUrls(page: Page): Promise<string[]> {
  return page.evaluate(
    () => (window as unknown as { __opened?: string[] }).__opened ?? [],
  );
}

/** Saves a screenshot under persona-sim/2026-12-25-lite/screenshots. */
export async function shot(page: Page, name: string): Promise<string> {
  fs.mkdirSync(SHOTS_DIR, { recursive: true });
  const file = path.join(SHOTS_DIR, `${name}.png`);
  await page.waitForTimeout(300);
  await page.screenshot({ path: file });
  return file;
}

/** Signs in by typing into the login form, as a person would. */
export async function loginThroughForm(
  page: Page,
  user: FakeUser,
): Promise<void> {
  const { tap, typeInto } = await import("./flutter-semantics");
  const roleLabel = { farmer: "Farmer", trucker: "Trucker", buyer: "Buyer" }[
    user.role
  ];
  await tap(page, new RegExp(`^${roleLabel}$`), { role: "button" });
  // As a person types it: 09xxxxxxxx.
  await typeInto(page, /phone/i, user.phoneNumber.replace("+251", "0"));
  await typeInto(page, /password/i, user.password);
  await tap(page, new RegExp(`^Login as ${roleLabel}$`), { role: "button" });
  await page.waitForURL((url) => !url.pathname.includes("/login"), {
    timeout: 30_000,
  });
  await enableSemantics(page);
}

export { screenText, waitForText };
