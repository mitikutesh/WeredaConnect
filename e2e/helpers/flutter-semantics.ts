/**
 * Driving a Flutter web (CanvasKit) app through its semantics tree.
 *
 * CanvasKit paints to a canvas, so there is no DOM to select. Flutter mirrors
 * the screen into `flt-semantics` nodes once semantics are switched on (a
 * click on `flt-semantics-placeholder`). This helper reads that tree (the
 * visible text of a screen) and clicks nodes by the centre of their box.
 */
import { expect, type Page } from "@playwright/test";

export interface SemNode {
  id: string;
  tag: string;
  role: string;
  /** aria-label, else the node's own text, else an input's value. */
  label: string;
  value: string;
  x: number;
  y: number;
  w: number;
  h: number;
  tappable: boolean;
  disabled: boolean;
  onScreen: boolean;
}

/** Loads `path` and waits until Flutter has painted and semantics are on. */
export async function openApp(page: Page, path = "/"): Promise<void> {
  await page.goto(path);
  await page.waitForSelector("flutter-view", { timeout: 60_000 });
  await enableSemantics(page);
}

export async function enableSemantics(page: Page): Promise<void> {
  await expect(async () => {
    await page.evaluate(() => {
      const placeholder = document.querySelector(
        "flt-semantics-placeholder",
      ) as HTMLElement | null;
      placeholder?.click();
    });
    const count = await page.evaluate(
      () => document.querySelectorAll('[id^="flt-semantic-node-"]').length,
    );
    expect(count).toBeGreaterThan(1);
  }).toPass({ timeout: 60_000, intervals: [500] });
}

/** Every semantics node that carries text, a label or an input, in tree order. */
export async function nodes(page: Page): Promise<SemNode[]> {
  return page.evaluate(() => {
    const out: SemNode[] = [];
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const all = document.querySelectorAll('[id^="flt-semantic-node-"]');
    for (const el of Array.from(all)) {
      let own = "";
      for (const child of Array.from(el.childNodes)) {
        if (child.nodeType === Node.TEXT_NODE) own += child.textContent ?? "";
        else if ((child as Element).tagName === "SPAN") {
          own += child.textContent ?? "";
        }
      }
      const input =
        el.tagName === "INPUT" || el.tagName === "TEXTAREA"
          ? (el as HTMLInputElement)
          : (el.querySelector(
              ":scope > input, :scope > textarea",
            ) as HTMLInputElement | null);
      // A text field's label sits on its <input>, not on the node.
      const aria =
        el.getAttribute("aria-label") || input?.getAttribute("aria-label") || "";
      const value = input?.value ?? "";
      const label = (aria || own || "").trim();
      if (!label && !input) continue;
      const r = el.getBoundingClientRect();
      out.push({
        id: el.id,
        tag: el.tagName.toLowerCase(),
        role: el.getAttribute("role") ?? (input ? "textbox" : ""),
        label,
        value,
        x: r.x,
        y: r.y,
        w: r.width,
        h: r.height,
        tappable: el.hasAttribute("flt-tappable"),
        disabled: el.getAttribute("aria-disabled") === "true",
        onScreen:
          r.width > 0 &&
          r.height > 0 &&
          r.x + r.width / 2 >= 0 &&
          r.x + r.width / 2 <= vw &&
          r.y + r.height / 2 >= 0 &&
          r.y + r.height / 2 <= vh,
      });
    }
    return out;
    // The page context has no SemNode type; the shape above is the contract.
    type SemNode = Record<string, unknown>;
  }) as unknown as Promise<SemNode[]>;
}

/** The text of the screen as the semantics tree holds it, one node a line. */
export async function screenText(page: Page): Promise<string> {
  const list = await nodes(page);
  return list
    .map((n) => [n.label, n.value].filter(Boolean).join(" "))
    .filter(Boolean)
    .join("\n");
}

type Matcher = string | RegExp;

function matches(m: Matcher, text: string): boolean {
  return typeof m === "string" ? text.includes(m) : m.test(text);
}

/** Waits until some node's text matches. Returns the screen text. */
export async function waitForText(
  page: Page,
  m: Matcher,
  timeout = 20_000,
): Promise<string> {
  let text = "";
  await expect(async () => {
    text = await screenText(page);
    expect(matches(m, text), `screen text:\n${text}`).toBe(true);
  }).toPass({ timeout, intervals: [300] });
  return text;
}

/** Waits until no node's text matches. */
export async function waitForNoText(
  page: Page,
  m: Matcher,
  timeout = 10_000,
): Promise<void> {
  await expect(async () => {
    const text = await screenText(page);
    expect(matches(m, text), `screen text:\n${text}`).toBe(false);
  }).toPass({ timeout, intervals: [300] });
}

export async function hasText(page: Page, m: Matcher): Promise<boolean> {
  return matches(m, await screenText(page));
}

export interface FindOptions {
  /** Restrict to a role: button, textbox, tab, checkbox, ... */
  role?: string;
  /** Which match, when several (0 first, -1 last). */
  nth?: number;
  timeout?: number;
  /** Take a node below the fold too (the caller scrolls). */
  offScreen?: boolean;
}

export async function find(
  page: Page,
  m: Matcher,
  opts: FindOptions = {},
): Promise<SemNode> {
  let found: SemNode | undefined;
  await expect(async () => {
    const list = (await nodes(page)).filter(
      (n) =>
        matches(m, n.label) &&
        (opts.role === undefined || n.role === opts.role) &&
        (opts.offScreen || n.onScreen),
    );
    const nth = opts.nth ?? 0;
    found = nth < 0 ? list[list.length + nth] : list[nth];
    expect(
      found,
      `no node matching ${m}${opts.role ? ` [${opts.role}]` : ""}; screen:\n${await screenText(page)}`,
    ).toBeTruthy();
  }).toPass({ timeout: opts.timeout ?? 20_000, intervals: [300] });
  return found!;
}

/** Clicks the centre of the first node whose text matches. */
export async function tap(
  page: Page,
  m: Matcher,
  opts: FindOptions = {},
): Promise<void> {
  const n = await find(page, m, opts);
  await page.mouse.click(n.x + n.w / 2, n.y + n.h / 2);
  await page.waitForTimeout(400);
}

/** Clicks a text field (by its label) and types into it, replacing what it holds. */
export async function typeInto(
  page: Page,
  m: Matcher,
  value: string,
  opts: FindOptions = {},
): Promise<void> {
  const n = await find(page, m, { role: "textbox", ...opts });
  await page.mouse.click(n.x + n.w / 2, n.y + n.h / 2);
  await page.waitForTimeout(250);
  await page.keyboard.press("ControlOrMeta+a");
  await page.keyboard.type(value, { delay: 15 });
  await page.waitForTimeout(200);
}

/** Scrolls the page content with the wheel at the middle of the viewport. */
export async function scroll(page: Page, dy: number): Promise<void> {
  const size = page.viewportSize() ?? { width: 390, height: 844 };
  await page.mouse.move(size.width / 2, size.height / 2);
  await page.mouse.wheel(0, dy);
  await page.waitForTimeout(500);
}

/** A readable dump of the screen for a failure message or the findings report. */
export async function dump(page: Page): Promise<string> {
  return (await nodes(page))
    .map(
      (n) =>
        `${n.onScreen ? " " : "~"}[${n.role || n.tag}] ${JSON.stringify(n.label)}${n.value ? ` = ${JSON.stringify(n.value)}` : ""} @${Math.round(n.x)},${Math.round(n.y)} ${Math.round(n.w)}x${Math.round(n.h)}${n.disabled ? " disabled" : ""}`,
    )
    .join("\n");
}

/**
 * Types a place name into a PlaceSelector field and tries to take the first
 * suggestion with the keyboard (arrow down, enter).
 *
 * BUG-L02: with semantics on, the suggestion list of this field never opens
 * (the same build shows it with semantics off), so nothing is picked and the
 * field only holds the typed text. Screens that accept typed text
 * (registration) still work; screens that need a picked place are driven
 * another way by the specs (browser location, "Repeat Last Trip") and the
 * pick itself is reported as NOT AUTOMATED.
 */
export async function pickPlace(
  page: Page,
  field: Matcher,
  query: string,
  opts: FindOptions = {},
): Promise<void> {
  await typeInto(page, field, query, opts);
  await page.waitForTimeout(900);
  await page.keyboard.press("ArrowDown");
  await page.waitForTimeout(150);
  await page.keyboard.press("Enter");
  await page.waitForTimeout(400);
}

/**
 * Closes the contact sheet (name, number, Copy, Call, Close) and waits until
 * it is gone. A tap during the sheet's opening animation is lost, so it retries.
 */
export async function closeContactSheet(page: Page): Promise<void> {
  await expect(async () => {
    if (/^Copy$/m.test(await screenText(page))) {
      await tap(page, /^Close$/, { role: "button", timeout: 2_000 });
      await page.waitForTimeout(500);
    }
    expect(await screenText(page)).not.toMatch(/^Copy$/m);
  }).toPass({ timeout: 15_000 });
}
