import { test, expect, shot, goTo, FULL_APP, TALL } from "../helpers/lite-harness";
import { tap, waitForText, screenText } from "../helpers/flutter-semantics";

test.use({ fakeMode: "full" });

/**
 * Journey 14: the same code built WITHOUT the LITE define, against the fake
 * switched to full-app answers. A sanity check that Lite took nothing away
 * from the full app: the Fayda step in registration and the payments entry.
 */
test("J14 full build: Fayda registration step is still there", async ({ fake, openAs }) => {
  const page = await openAs(null, { app: FULL_APP, viewport: TALL });
  await tap(page, /Register/, { role: "button" });
  await waitForText(page, "Select Role");
  await tap(page, /^Trucker\n/, { role: "button" });
  const first = await waitForText(page, "Step 1 of 4");
  await shot(page, "j14-1-full-register-role");
  expect(first).toContain("Next you verify with Fayda");
  await tap(page, /^Continue$/, { role: "button" });
  const fayda = await waitForText(page, "Fayda Identity Verification");
  await shot(page, "j14-2-full-register-fayda-step");
  expect(fayda).toContain("Step 2 of 4");
  expect(fayda).toMatch(/^Verify with Fayda$/m);
  expect(fayda).toContain("A verified Fayda ID is required to create an account");
  // The step cannot be walked past: no Continue on it.
  expect(fayda).not.toMatch(/^Continue$/m);
  expect(fake.calls("POST", "/auth/register")).toEqual([]);
});

test("J14 full build: payments entry is still there", async ({ fake, openAs }) => {
  const page = await openAs(fake.buyer, { app: FULL_APP, viewport: TALL });
  await page.waitForTimeout(2500);
  const home = await screenText(page);
  await shot(page, "j14-3-full-buyer-home");
  expect(home).toMatch(/^Deliveries$/m);
  expect(home).toMatch(/^Orders$/m);
  await goTo(page, "/payments");
  const payments = await waitForText(page, "My Payments");
  await shot(page, "j14-4-full-payments");
  expect(payments).toContain("Funds Held Safely");
  expect(payments).toContain("Refunded");
  await goTo(page, "/profile");
  const profile = await waitForText(page, "Escrow History");
  await shot(page, "j14-5-full-profile-money");
  expect(profile).toContain("Wallet");
  expect(profile).toContain("In Escrow (ETB)");
  expect(profile).toContain("Verify with Fayda");
});
