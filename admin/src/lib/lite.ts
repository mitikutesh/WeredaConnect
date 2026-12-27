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
