/**
 * Wording rules of the Lite release (lite-mode.md invariant 2 and section 6):
 * no screen speaks of escrow, Telebirr, Fayda, a wallet, payouts, refunds,
 * commission, "verified", QR codes or deliveries.
 *
 * The Amharic and Afan Oromo terms are the ones the app's own arb files use
 * for those words (mobile/lib/shared/l10n/app_am.arb, app_om.arb), looked up
 * by the English value of the same key.
 */
import * as fs from "fs";
import * as path from "path";
import type { Page } from "@playwright/test";
import { screenText } from "./flutter-semantics";

export type Lang = "en" | "am" | "om";

export interface ForbiddenTerm {
  word: string;
  re: RegExp;
}

export const FORBIDDEN: Record<Lang, ForbiddenTerm[]> = {
  en: [
    { word: "escrow", re: /escrow/i },
    { word: "Telebirr", re: /telebirr/i },
    { word: "Fayda", re: /fayda/i },
    { word: "wallet", re: /wallet/i },
    { word: "payout", re: /payout/i },
    { word: "refund", re: /refund/i },
    { word: "commission", re: /commission/i },
    { word: "verified", re: /verified/i },
    { word: "QR", re: /\bQR\b/ },
    { word: "deliver", re: /deliver/i },
    { word: "book", re: /\bbook(s|ed|ing|ings)?\b/i },
    // "order" as a noun for a request. "Older order" is the one allowed
    // phrase: the read-only note on an order of the full app (1.1.1).
    { word: "order", re: /\borders?\b(?<!\bolder orders?)/i },
    { word: "find truckers", re: /find truckers/i },
  ],
  am: [
    { word: "escrow (ኢስክሮ)", re: /ኢስክሮ/ },
    { word: "Telebirr (ቴሌብር)", re: /ቴሌብር|telebirr/i },
    { word: "Fayda (ፋይዳ)", re: /ፋይዳ|fayda/i },
    { word: "wallet (ዋሌት)", re: /ዋሌት/ },
    { word: "refund (ተመላሽ, ተመልሷል)", re: /ተመላሽ|ተመልሷል|ይመለስለታል/ },
    { word: "commission (ኮሚሽን)", re: /ኮሚሽን/ },
    { word: "verified (የተረጋገጠ, ተረጋግጧል)", re: /የተረጋገጠ|የተረጋገጡ|ተረጋግጧል/ },
    { word: "QR (ኪዩአር)", re: /ኪዩአር|\bQR\b/ },
    { word: "delivery (ማድረሻ, ደርሷል)", re: /ማድረሻ|ደርሷል/ },
  ],
  om: [
    { word: "escrow (Eeskiroo)", re: /eeskiroo/i },
    { word: "Telebirr", re: /telebirr/i },
    { word: "Fayda (Faayidaa)", re: /faayidaa|fayda/i },
    { word: "wallet (Waaleetii)", re: /waaleetii/i },
    { word: "refund (Deebifame, maallaqni deebi'e)", re: /deebifame|deebii eegamaa|maallaq\S* \S*deebi/i },
    { word: "commission (Komishiinii)", re: /komishiinii/i },
    { word: "verified (Mirkanaa'e)", re: /mirkanaa['’]/i },
    { word: "QR", re: /\bQR\b/ },
    { word: "delivery (Geejjibaalee, Geejjibame)", re: /geejjibaalee|geejjibame/i },
  ],
};

const arbCache = new Map<Lang, Record<string, string>>();

export interface WordingHit {
  lang: Lang;
  screen: string;
  word: string;
  line: string;
}

function readArb(lang: Lang): Record<string, string> {
  let arb = arbCache.get(lang);
  if (!arb) {
    const file = path.join(__dirname, "..", "..", "mobile", "lib", "shared", "l10n", `app_${lang}.arb`);
    arb = JSON.parse(fs.readFileSync(file, "utf8")) as Record<string, string>;
    arbCache.set(lang, arb);
  }
  return arb;
}

interface ArbTerm {
  key: string;
  word: string;
  value: string;
  re: RegExp;
}

const arbTermCache = new Map<Lang, ArbTerm[]>();

/**
 * The app's own am or om strings for every key whose English text holds a
 * forbidden word: if the English says "Deliver to", its translation on an
 * Amharic screen is the same finding. A translation that a clean key shares
 * (the same word used for "To" and "Deliver to") is left out, since the
 * screen text cannot tell which key drew it.
 */
function arbTerms(lang: Lang): ArbTerm[] {
  let terms = arbTermCache.get(lang);
  if (terms) return terms;
  const en = readArb("en");
  const tr = readArb(lang);
  const esc = (v: string) => v.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const clean = new Set<string>();
  const dirty: ArbTerm[] = [];
  for (const [key, english] of Object.entries(en)) {
    if (key.startsWith("@") || typeof english !== "string") continue;
    const value = tr[key];
    if (typeof value !== "string" || value.trim().length < 3) continue;
    // Placeholder names ({booked}, {orderId}) are not words on the screen.
    const words = english.replace(/\{\w+\}/g, " ");
    const term = FORBIDDEN.en.find((t) => t.re.test(words));
    if (!term) {
      clean.add(value);
      continue;
    }
    const body = esc(value).replace(/\\\{\w+\\\}/g, ".+");
    dirty.push({ key, word: `${term.word} (${key})`, value, re: new RegExp(`^${body}( .+)?$`) });
  }
  terms = dirty.filter((t) => !clean.has(t.value));
  arbTermCache.set(lang, terms);
  return terms;
}

/** The forbidden terms in `text`, one hit per offending line. */
export function findForbidden(text: string, lang: Lang, screen: string): WordingHit[] {
  const hits: WordingHit[] = [];
  for (const raw of text.split("\n")) {
    const line = raw.trim();
    if (!line) continue;
    const byWord = FORBIDDEN[lang].filter((term) => term.re.test(line));
    for (const term of byWord) hits.push({ lang, screen, word: term.word, line });
    if (lang !== "en" && byWord.length === 0) {
      const term = arbTerms(lang).find((t) => t.re.test(line));
      if (term) hits.push({ lang, screen, word: term.word, line });
    }
  }
  return hits;
}

const EVIDENCE = path.join(__dirname, "..", "persona-sim", "2026-12-25-lite", "evidence");

/**
 * Reads the screen and appends what it says, and any forbidden term in it, to
 * evidence/wording-<lang>.jsonl. Journeys 1 to 11 call this on every screen
 * they visit; it never fails a journey. Journey 12 asserts.
 */
export async function recordWording(page: Page, screen: string, lang: Lang = "en"): Promise<WordingHit[]> {
  const text = await screenText(page);
  const hits = findForbidden(text, lang, screen);
  fs.mkdirSync(EVIDENCE, { recursive: true });
  fs.appendFileSync(
    path.join(EVIDENCE, `wording-${lang}.jsonl`),
    JSON.stringify({ screen, hits, text }) + "\n",
  );
  return hits;
}

/** The app's own string for `key` in `lang`, with `{placeholders}` filled from `params`. */
export function l10n(lang: Lang, key: string, params: Record<string, string> = {}): string {
  const value = readArb(lang)[key];
  if (typeof value !== "string") throw new Error(`no l10n key ${key} in app_${lang}.arb`);
  return value.replace(/\{(\w+)\}/g, (_, name) => params[name] ?? `{${name}}`);
}

/** A regex that matches `l10n(lang, key)` as a whole node label. */
export function label(lang: Lang, key: string, params: Record<string, string> = {}): RegExp {
  const text = l10n(lang, key, params).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`^${text}$`);
}
