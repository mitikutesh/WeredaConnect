import * as fs from "fs";
import * as path from "path";
import type { Page } from "@playwright/test";
import { test, expect, shot, goTo, seedSession, SIM_DIR, TALL } from "../helpers/lite-harness";
import { enableSemantics, find, nodes, screenText, tap, typeInto, waitForText } from "../helpers/flutter-semantics";
import { findForbidden, l10n, type Lang, type WordingHit } from "../helpers/lite-wording";
import type { FakeUser, LiteFakeApi } from "../helpers/lite-fake-api";

/**
 * Journey 12: the wording sweep. Every screen of journeys 1 to 11 is opened
 * again in English, Amharic and Afan Oromo (the language is switched in the
 * app, on the login screen), its words are read through the semantics tree,
 * and none may speak of escrow, Telebirr, Fayda, a wallet, payouts, refunds,
 * commission, "verified", QR codes or deliveries.
 *
 * Screens are reached by route and by the app's own strings for each language
 * (read from the arb files), so the same walk works in all three.
 */

const LANG_BUTTON: Record<Lang, RegExp> = {
  en: /^English$/,
  am: /^አማርኛ$/,
  om: /^Afaan Oromoo$/,
};

const en = JSON.parse(
  fs.readFileSync(path.join(__dirname, "..", "..", "mobile", "lib", "shared", "l10n", "app_en.arb"), "utf8"),
) as Record<string, unknown>;

/** The label of an English string in `lang`: every key whose English value is `text`. */
function tr(lang: Lang, text: string): RegExp {
  const keys = Object.keys(en).filter((k) => !k.startsWith("@") && en[k] === text);
  if (keys.length === 0) throw new Error(`no arb key has the English value "${text}"`);
  const values = [...new Set(keys.map((k) => l10n(lang, k)))];
  const esc = (v: string) => v.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`^(${values.map(esc).join("|")})$`, "m");
}

/** English arb values that are whole sentences or labels, to spot text left in English. */
const englishValues = new Set(
  Object.entries(en)
    .filter(([k, v]) => !k.startsWith("@") && typeof v === "string" && /[a-z]{3,} [a-z]{3,}/i.test(v) && !v.includes("{"))
    .map(([, v]) => v as string),
);

interface Sweep {
  lang: Lang;
  screens: { screen: string; text: string }[];
  hits: WordingHit[];
  notReached: { screen: string; why: string }[];
  leftInEnglish: { screen: string; line: string }[];
}

async function sweepLanguage(
  lang: Lang,
  fake: LiteFakeApi,
  openAs: (user: FakeUser | null, opts?: Record<string, unknown>) => Promise<Page>,
): Promise<Sweep> {
  const out: Sweep = { lang, screens: [], hits: [], notReached: [], leftInEnglish: [] };
  const teff = fake.crops.get("c0000001-0000-4000-8000-000000000001")!;
  const trip = [...fake.trips.values()].find((t) => t.truckerId === fake.trucker.userId)!;
  const order = {
    created: fake.addOrder({ crop: teff, quantity: 100 }),
    accepted: fake.addOrder({ crop: teff, quantity: 200, status: "accepted" }),
    settled: fake.addOrder({ crop: teff, quantity: 300, status: "settled" }),
    rejected: fake.addOrder({ crop: teff, quantity: 400, status: "rejected" }),
    cancelled: fake.addOrder({ crop: teff, quantity: 500, status: "cancelled" }),
  };
  fake.addMessage({ from: fake.buyer, to: fake.farmer, contextType: "order", contextId: order.accepted.orderId, body: "Selam" });
  fake.addMessage({ from: fake.farmer, to: fake.buyer, contextType: "order", contextId: order.accepted.orderId, body: "Selam, 0911223344" });
  fake.addMessage({ from: fake.buyer, to: fake.farmer, contextType: "order", contextId: order.rejected.orderId, body: "Selam" });
  fake.addMessage({ from: fake.buyer, to: fake.trucker, contextType: "trip", contextId: trip.tripId, body: "Selam" });
  fake.notify(fake.farmer.userId, "order_request", order.created);
  fake.notify(fake.buyer.userId, "farmer_accepted", order.accepted);
  fake.notify(fake.buyer.userId, "order_rejected", order.rejected);
  fake.notify(fake.buyer.userId, "order_settled", order.settled);
  fake.notify(fake.farmer.userId, "order_cancelled", order.cancelled);

  const read = async (page: Page, screen: string) => {
    await page.waitForTimeout(700);
    const text = await screenText(page);
    out.screens.push({ screen, text });
    out.hits.push(...findForbidden(text, lang, screen));
    if (lang !== "en") {
      for (const line of text.split("\n")) {
        if (englishValues.has(line.trim()) && l10nDiffers(lang, line.trim())) {
          out.leftInEnglish.push({ screen, line: line.trim() });
        }
      }
    }
  };
  /** One screen of the walk: a failure to reach it is recorded, the walk goes on. */
  const visit = async (page: Page, screen: string, reach: () => Promise<void>, after?: () => Promise<void>) => {
    try {
      await reach();
      await read(page, screen);
    } catch (e) {
      out.notReached.push({ screen, why: String(e).split("\n")[0].slice(0, 200) });
    }
    try {
      await after?.();
    } catch {
      /* leaving a screen is best effort: the next visit starts from a route */
    }
  };
  const back = async (page: Page) => {
    const b = (await nodes(page)).find((n) => n.role === "button" && n.x < 80 && n.y < 80);
    if (b) await page.mouse.click(b.x + b.w / 2, b.y + b.h / 2);
    await page.waitForTimeout(600);
  };
  /** The bottom bar item at `index` from the left (labels differ per language). */
  const navItem = async (page: Page, index: number) => {
    const bar = (await nodes(page))
      .filter((n) => n.role === "button" && n.y > TALL.height - 90 && n.h < 90)
      .sort((a, b) => a.x - b.x);
    const n = bar.at(index)!;
    await page.mouse.click(n.x + n.w / 2, n.y + n.h / 2);
    await page.waitForTimeout(1500);
  };
  const open = async (user: FakeUser | null) => {
    const page = await openAs(null, { viewport: TALL });
    await tap(page, LANG_BUTTON[lang], { role: "button" });
    await page.waitForTimeout(800);
    if (user) {
      await seedSession(page, fake, user);
      await page.waitForTimeout(2500);
      await enableSemantics(page);
    }
    return page;
  };

  // Signed out: login, the three registration steps.
  {
    const page = await open(null);
    await visit(page, "login", async () => {});
    if (lang !== "en") await shot(page, `j12-${lang}-login`);
    await visit(page, "register: role", async () => {
      const buttons = (await nodes(page)).filter((n) => n.role === "button");
      const last = buttons.at(-1)!;
      await page.mouse.click(last.x + last.w / 2, last.y + last.h / 2);
      await waitForText(page, tr(lang, "Select Role"));
    });
    await visit(page, "register: personal info (trucker)", async () => {
      await tap(page, new RegExp(`^${l10n(lang, "trucker")}\\n`), { role: "button" });
      await tap(page, tr(lang, "Continue"), { role: "button" });
      await waitForText(page, tr(lang, "Personal Info"));
    });
    await page.context().close();
  }

  // Farmer.
  {
    const page = await open(fake.farmer);
    await visit(page, "farmer: home", async () => {});
    if (lang !== "en") await shot(page, `j12-${lang}-farmer-home`);
    await visit(page, "farmer: notifications", async () => {
      const bell = (await nodes(page)).filter((n) => n.role === "button" && n.y < 120 && n.x > 250).sort((a, b) => a.x - b.x)[0];
      await page.mouse.click(bell.x + bell.w / 2, bell.y + bell.h / 2);
      await page.waitForTimeout(1200);
    }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
    await visit(page, "farmer: my crops", () => goTo(page, "/my-crops"));
    await visit(page, "farmer: create listing", () => navItem(page, -1), () => back(page));
    await visit(page, "farmer: requests", () => goTo(page, "/orders"));
    for (const [status, o] of Object.entries(order)) {
      await visit(page, `farmer: request (${status})`, async () => {
        await goTo(page, `/orders/${o.orderId}`);
        await waitForText(page, fake.buyer.displayName);
      });
      if (status === "created") {
        await visit(page, "farmer: decline reasons", async () => {
          await tap(page, tr(lang, "Decline"), { role: "button" });
          await page.waitForTimeout(1000);
        }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
      }
      if (status === "accepted") {
        await visit(page, "farmer: contact sheet (buyer)", async () => {
          await tap(page, new RegExp(`\\+?${fake.buyer.displayName}`), { role: "button", nth: -1 });
          await waitForText(page, fake.buyer.phoneNumber);
        }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(600); });
        await visit(page, "farmer: mark completed confirm", async () => {
          await tap(page, tr(lang, "Mark as completed"), { role: "button" });
          await page.waitForTimeout(1000);
        }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
        await visit(page, "farmer: cancel confirm", async () => {
          await tap(page, tr(lang, "Cancel request"), { role: "button" });
          await page.waitForTimeout(1000);
        }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
      }
      if (status === "settled") {
        await visit(page, "farmer: rating dialog", async () => {
          const rate = (await nodes(page)).filter((n) => n.role === "button").at(-1)!;
          await page.mouse.click(rate.x + rate.w / 2, rate.y + rate.h / 2);
          await waitForText(page, tr(lang, "Submit Rating"));
        }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
      }
      await back(page);
    }
    await visit(page, "farmer: messages", () => goTo(page, "/messages"));
    await visit(page, "farmer: chat (open thread)", async () => {
      await tap(page, /Selam, 0911223344/, { nth: 0 });
      await find(page, /./, { role: "textbox" });
    });
    // The menu button's label is Flutter's own tooltip, not an app string.
    const openMenu = async () => {
      const menu = (await nodes(page)).find((n) => n.role === "button" && n.y < 80 && n.x > 300)!;
      await page.mouse.click(menu.x + menu.w / 2, menu.y + menu.h / 2);
      await page.waitForTimeout(700);
    };
    await visit(page, "farmer: chat menu", openMenu);
    await visit(page, "farmer: block confirm", async () => {
      await tap(page, tr(lang, "Block user"));
      await page.waitForTimeout(900);
    }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
    await visit(page, "farmer: report user", async () => {
      await openMenu();
      await tap(page, tr(lang, "Report user"));
      await page.waitForTimeout(900);
    }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); await back(page); });
    await visit(page, "farmer: profile", () => goTo(page, "/profile"));
    await visit(page, "farmer: settings", () => goTo(page, "/settings"));
    await page.context().close();
  }

  // Trucker.
  {
    const page = await open(fake.trucker);
    await visit(page, "trucker: home", async () => {});
    await visit(page, "trucker: my trips", () => goTo(page, "/trips"));
    await visit(page, "trucker: trip detail", async () => {
      await tap(page, /Bishoftu|ቢሾፍቱ|Bishooftuu/, { nth: 0 });
      await page.waitForTimeout(1500);
    }, () => back(page));
    await visit(page, "trucker: create trip", () => navItem(page, -1), () => back(page));
    await visit(page, "trucker: messages", () => goTo(page, "/messages"));
    await visit(page, "trucker: chat (trip thread)", async () => {
      await tap(page, new RegExp(fake.buyer.displayName), { nth: 0 });
      await find(page, /./, { role: "textbox" });
    }, () => back(page));
    await visit(page, "trucker: profile", () => goTo(page, "/profile"));
    await page.context().close();
  }

  // Buyer.
  {
    const page = await open(fake.buyer);
    await visit(page, "buyer: market", async () => {});
    if (lang !== "en") await shot(page, `j12-${lang}-buyer-market`);
    await visit(page, "buyer: crop detail", async () => {
      await tap(page, new RegExp(`${fake.farmer.displayName}`), { role: "button", nth: 0 });
      await waitForText(page, tr(lang, "Call the farmer"));
    });
    if (lang !== "en") await shot(page, `j12-${lang}-buyer-crop-detail`);
    await visit(page, "buyer: reveal disclaimer", async () => {
      await tap(page, tr(lang, "Call the farmer"), { role: "button" });
      await waitForText(page, tr(lang, "Before you call"));
    });
    await visit(page, "buyer: contact sheet (farmer)", async () => {
      await tap(page, tr(lang, "Show the number"), { role: "button" });
      await waitForText(page, fake.farmer.phoneNumber);
    }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(600); });
    await visit(page, "buyer: send request", async () => {
      await tap(page, tr(lang, "Send request"), { role: "button" });
      await page.waitForTimeout(1200);
      await typeInto(page, /./, "100", { role: "textbox", nth: 0 });
    }, async () => { await back(page); await back(page); });
    if (lang !== "en") await shot(page, `j12-${lang}-buyer-send-request`);
    await visit(page, "buyer: trips", () => goTo(page, "/trips"));
    await visit(page, "buyer: trip detail", async () => {
      await tap(page, new RegExp(fake.trucker.displayName), { nth: 0 });
      await waitForText(page, tr(lang, "Call the trucker"));
    }, () => back(page));
    await visit(page, "buyer: requests", () => goTo(page, "/orders"));
    for (const [status, o] of Object.entries(order)) {
      await visit(page, `buyer: request (${status})`, async () => {
        await goTo(page, `/orders/${o.orderId}`);
        await waitForText(page, fake.farmer.displayName);
      }, () => back(page));
    }
    if (lang !== "en") await shot(page, `j12-${lang}-buyer-request-cancelled`);
    await visit(page, "buyer: notifications", async () => {
      await goTo(page, "/");
      const bell = (await nodes(page)).filter((n) => n.role === "button" && n.y < 120 && n.x > 250).sort((a, b) => a.x - b.x)[0];
      await page.mouse.click(bell.x + bell.w / 2, bell.y + bell.h / 2);
      await page.waitForTimeout(1200);
    }, async () => { await page.keyboard.press("Escape"); await page.waitForTimeout(500); });
    await visit(page, "buyer: intent form", () => navItem(page, -1));
    await visit(page, "buyer: intent matches", async () => {
      await tap(page, tr(lang, "Teff"), { role: "button" });
      await typeInto(page, /./, "500", { role: "textbox", nth: 0 });
      const buttons = (await nodes(page)).filter((n) => n.role === "button");
      const findMatches = buttons.at(-1)!;
      await page.mouse.click(findMatches.x + findMatches.w / 2, findMatches.y + findMatches.h / 2);
      await waitForText(page, fake.farmer.displayName);
    }, async () => { await back(page); });
    await visit(page, "buyer: messages", () => goTo(page, "/messages"));
    await visit(page, "buyer: chat (closed thread)", async () => {
      // The thread of the rejected request (400 kg).
      const row = (await nodes(page)).find(
        (n) => n.role === "button" && n.label.includes(fake.farmer.displayName) && n.label.includes("400"),
      )!;
      await page.mouse.click(row.x + row.w / 2, row.y + row.h / 2);
      await page.waitForTimeout(1500);
      expect((await nodes(page)).some((n) => n.role === "textbox")).toBe(false);
    }, () => back(page));
    await visit(page, "buyer: profile", () => goTo(page, "/profile"));
    await visit(page, "buyer: settings", () => goTo(page, "/settings"));
    await page.context().close();
  }
  return out;
}

function l10nDiffers(lang: Lang, english: string): boolean {
  const keys = Object.keys(en).filter((k) => !k.startsWith("@") && en[k] === english);
  return keys.some((k) => {
    try {
      return l10n(lang, k) !== english;
    } catch {
      return false;
    }
  });
}

for (const lang of ["en", "am", "om"] as Lang[]) {
  test(`J12 wording sweep: ${lang}`, async ({ fake, openAs }) => {
    test.setTimeout(600_000);
    const sweep = await sweepLanguage(lang, fake, openAs as never);
    const dir = path.join(SIM_DIR, "wording");
    fs.mkdirSync(dir, { recursive: true });
    const unique = (hits: WordingHit[]) => [...new Map(hits.map((h) => [`${h.screen}|${h.word}|${h.line}`, h])).values()];
    const report = {
      lang,
      screensRead: sweep.screens.map((s) => s.screen),
      notReached: sweep.notReached,
      forbidden: unique(sweep.hits),
      leftInEnglish: [...new Map(sweep.leftInEnglish.map((l) => [`${l.screen}|${l.line}`, l])).values()],
    };
    fs.writeFileSync(path.join(dir, `wording-${lang}.json`), JSON.stringify(report, null, 1) + "\n");
    fs.writeFileSync(
      path.join(dir, `screens-${lang}.txt`),
      sweep.screens.map((s) => `## ${s.screen}\n${s.text}\n`).join("\n"),
    );
    console.log(`WORDING ${lang}: ${report.screensRead.length} screens, not reached ${JSON.stringify(report.notReached)}`);
    console.log(`WORDING ${lang} forbidden: ${JSON.stringify(report.forbidden, null, 1)}`);
    console.log(`WORDING ${lang} left in English: ${JSON.stringify(report.leftInEnglish)}`);
    expect.soft(report.notReached, "every screen of the walk was reached").toEqual([]);
    expect.soft(report.forbidden, `forbidden wording in ${lang}`).toEqual([]);
    expect(report.screensRead.length).toBeGreaterThan(40);
  });
}
