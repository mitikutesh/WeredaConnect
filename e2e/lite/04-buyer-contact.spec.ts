import { test, expect, shot, goTo, openedUrls, loginThroughForm, TALL } from "../helpers/lite-harness";
import { closeContactSheet, tap, waitForText, waitForNoText, screenText } from "../helpers/flutter-semantics";
import { recordWording, l10n } from "../helpers/lite-wording";

/**
 * Journey 4: the buyer sees ALL crops and ALL trips, reveals a farmer's and a
 * trucker's number (disclaimer once, cached afterwards, a `tel:` action), and
 * each reveal error shows a clear text (lite-mode.md section 3).
 */
test("J4 buyer: all crops, all trips, call through the reveal", async ({ fake, openAs }) => {
  const page = await openAs(null, { viewport: TALL });
  const reveals = () => fake.calls("POST", "/contact/reveal");

  await test.step("logs in, the market shows every farmer's crop", async () => {
    await loginThroughForm(page, fake.buyer);
    const market = await waitForText(page, /Maize ·/);
    await recordWording(page, "buyer market");
    await shot(page, "j04-buyer-1-market-all-crops");
    expect(market).toContain("Abebe Kebede");
    expect(market).toContain("Chaltu Bekele");
    // No list response carries a phone (invariant 3).
    for (const c of fake.calls("GET", "/crops").concat(fake.calls("GET", "/trips"))) {
      expect(JSON.stringify(c.response)).not.toMatch(/\+2519|[Pp]hone":"\S/);
    }
  });

  await test.step("the trips list shows every trucker's trip", async () => {
    await goTo(page, "/trips");
    const trips = await waitForText(page, /Girma Tesfaye/);
    await recordWording(page, "buyer trips");
    await shot(page, "j04-buyer-2-all-trips");
    expect(trips).toContain("Tadesse Worku");
    expect(trips).toContain("Every open trip from every trucker");
    await goTo(page, "/");
  });

  await test.step("crop: Call shows the disclaimer once, then the number and a tel: action", async () => {
    await tap(page, /^Teff ·/, { role: "button" });
    await waitForText(page, "Call the farmer");
    await recordWording(page, "buyer crop detail");
    await shot(page, "j04-buyer-3-crop-detail");
    await tap(page, /^Call the farmer$/, { role: "button" });
    const dialog = await waitForText(page, "Before you call");
    expect(dialog).toContain(l10n("en", "liteDisclaimer"));
    await recordWording(page, "reveal disclaimer");
    await shot(page, "j04-buyer-4-disclaimer");
    expect(reveals().length, "no reveal before the disclaimer is accepted").toBe(0);
    await tap(page, /^Show the number$/, { role: "button" });
    const sheet = await waitForText(page, /\+251 ?900 ?100 ?001/);
    await recordWording(page, "contact sheet (farmer)");
    await shot(page, "j04-buyer-5-number-shown");
    expect(sheet).toContain("Abebe Kebede");
    expect(reveals().length).toBe(1);
    expect(reveals()[0].body).toEqual({ listingType: "crop", listingId: "c0000001-0000-4000-8000-000000000001" });
    expect(fake.audit).toHaveLength(1);
    expect(JSON.stringify(fake.audit[0])).not.toContain("+251");

    await tap(page, /^Call$/, { role: "button" });
    await expect.poll(() => openedUrls(page)).toContain("tel:+251900100001");
  });

  await test.step("Call again: no second disclaimer, no second reveal request (cached)", async () => {
    if (await screenText(page).then((t) => /^Close$/m.test(t))) {
      await closeContactSheet(page);
    }
    await waitForNoText(page, /^Copy$/m);
    await tap(page, /^Call the farmer$/, { role: "button" });
    const again = await waitForText(page, "+251900100001");
    expect(again).not.toContain("Before you call");
    expect(reveals().length, "the second Call used the number kept on the device").toBe(1);
    await closeContactSheet(page);
    await tap(page, /^Back$/, { role: "button" });
  });

  await test.step("trip: Call the trucker reveals the trucker's number", async () => {
    await goTo(page, "/trips");
    await tap(page, /Trucker: Tadesse Worku/);
    await waitForText(page, "Call the trucker");
    await recordWording(page, "buyer trip detail");
    await shot(page, "j04-buyer-6-trip-detail");
    await tap(page, /^Call the trucker$/, { role: "button" });
    const sheet = await waitForText(page, "+251900100002");
    expect(sheet).toContain("Tadesse Worku");
    expect(sheet).not.toContain("Before you call");
    await recordWording(page, "contact sheet (trucker)");
    await shot(page, "j04-buyer-7-trucker-number");
    expect(reveals().length).toBe(2);
    expect(reveals()[1].body).toMatchObject({ listingType: "trip" });
    await closeContactSheet(page);
    await tap(page, /^Back$/, { role: "button" });
  });

  await test.step("reveal errors each show a clear text", async () => {
    const maize = fake.crops.get("c0000002-0000-4000-8000-000000000002")!;
    await goTo(page, "/");
    await tap(page, /^Maize ·/, { role: "button" });
    await waitForText(page, "Call the farmer");

    // Rate limit: 30 other listings already revealed today.
    fake.useRevealQuota(fake.buyer, 30);
    await tap(page, /^Call the farmer$/, { role: "button" });
    await waitForText(page, l10n("en", "liteContactRateLimited"));
    await recordWording(page, "reveal error: rate limited");
    await shot(page, "j04-buyer-8-error-rate-limited");
    expect(reveals().at(-1)).toMatchObject({ status: 429, response: { error: { code: "CONTACT_RATE_LIMITED" } } });
    fake.reveals.get(fake.buyer.userId)!.clear();
    await waitForNoText(page, l10n("en", "liteContactRateLimited"), 15_000);

    // Blocked: the second farmer has blocked the buyer.
    fake.farmer2.blockedUserIds.push(fake.buyer.userId);
    await tap(page, /^Call the farmer$/, { role: "button" });
    await waitForText(page, l10n("en", "liteContactBlocked"));
    await recordWording(page, "reveal error: blocked");
    await shot(page, "j04-buyer-9-error-blocked");
    expect(reveals().at(-1)).toMatchObject({ status: 403, response: { error: { code: "CONTACT_BLOCKED" } } });
    fake.farmer2.blockedUserIds = [];
    await waitForNoText(page, l10n("en", "liteContactBlocked"), 15_000);

    // Not found: the listing was sold while the buyer looked at it.
    maize.status = "sold";
    await tap(page, /^Call the farmer$/, { role: "button" });
    await waitForText(page, l10n("en", "liteContactNotFound"));
    await recordWording(page, "reveal error: not found");
    await shot(page, "j04-buyer-10-error-not-found");
    expect(reveals().at(-1)).toMatchObject({ status: 404, response: { error: { code: "CONTACT_NOT_FOUND" } } });
    expect(await screenText(page)).not.toMatch(/\+2519001000004/);
  });

  await test.step("revealed numbers are wiped when the session ends: after sign out and sign in, Call reveals again", async () => {
    const maize = fake.crops.get("c0000002-0000-4000-8000-000000000002")!;
    maize.status = "available";
    await tap(page, /^Back$/, { role: "button" });
    await goTo(page, "/profile");
    await tap(page, /^Logout$/, { role: "button" });
    await page.waitForTimeout(800);
    // A confirm step, if the app asks for one.
    if (!/Login as/.test(await screenText(page))) {
      await tap(page, /^(Logout|Log out|Yes|Confirm)$/, { role: "button", nth: -1 });
    }
    await waitForText(page, /Login as/);
    await shot(page, "j04-buyer-11-signed-out");
    await loginThroughForm(page, fake.buyer);
    await waitForText(page, /^Teff ·/m);
    const before = reveals().length;
    await tap(page, /^Teff ·/, { role: "button" });
    await tap(page, /^Call the farmer$/, { role: "button" });
    await page.waitForTimeout(1000);
    // The disclaimer may or may not show again; the number must be asked for again.
    if ((await screenText(page)).includes("Before you call")) {
      await tap(page, /^Show the number$/, { role: "button" });
    }
    await waitForText(page, "+251900100001");
    await shot(page, "j04-buyer-12-revealed-again");
    expect(reveals().length, "the number kept on the device was wiped at sign out").toBe(before + 1);
    expect(reveals().at(-1)).toMatchObject({ status: 200 });
    await closeContactSheet(page);
  });
});
