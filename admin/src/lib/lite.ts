/* Lite mode (specs/contracts/lite-mode.md): a release with no Fayda, no escrow, no payments, no disputes
 * and no deliveries. There is no money, dispute or delivery to show there (and the server does not serve
 * the money routes), so the admin leaves those pages out of the router and the sidebar. One build flag, VITE_LITE: the string "true" turns Lite on, anything
 * else (or nothing) is the full admin, unchanged. */

/** True in a Lite build. Read on each call so a test can switch it with vi.stubEnv. */
export function isLite(): boolean {
  return import.meta.env.VITE_LITE === "true";
}

/** The sidebar paths a Lite build leaves out. Their detail routes go with them. */
export const LITE_HIDDEN_PATHS: ReadonlySet<string> = new Set([
  "/escrows",
  "/disputes",
  "/payouts",
  "/stuck-orders",
  "/unapplied-payments",
  "/reputation-appeals",
  "/transactions",
  "/revenue",
  "/analytics",
  "/compliance",
  // The manual is the full-app one (escrow, payouts, disputes), so a Lite build does not serve it.
  "/manual",
]);

/* Edition identity. Lite is a product of its own, not a version of the full app, so a Lite admin
 * says so wherever it names itself: the sidebar, the sign-in page and the browser tab. */

/** The product this admin belongs to. */
export function productName(): string {
  return isLite() ? "WeredaConnect Lite" : "WeredaConnect";
}

/** The i18n key of the admin's own name. */
export function appTitleKey(): "app.titleLite" | "app.title" {
  return isLite() ? "app.titleLite" : "app.title";
}

/** Which build this is, for the sidebar: the edition and the short commit (VITE_BUILD_SHA, set by
 * the deploy workflow). Empty for a full admin built without a commit, which then shows nothing. */
export function buildLabel(): string {
  const sha = String(import.meta.env.VITE_BUILD_SHA ?? "").trim().slice(0, 7);
  return [isLite() ? "Lite" : "", sha].filter(Boolean).join(" ");
}
