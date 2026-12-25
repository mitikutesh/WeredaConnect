import { test, expect, shot, goTo, loginThroughForm, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";

/**
 * Journey 3: the trucker logs in, creates a trip, sees only their own trips,
 * has no way to see crops or other truckers' trips, and no bookings section.
 */
test("J3 trucker: create a trip, own trips only, no crops, no bookings", async ({ fake, openAs }) => {
  const page = await openAs(null, { viewport: TALL });
  const seen: string[] = [];
  const look = async (name: string) => {
    seen.push(await screenText(page));
    await recordWording(page, name);
  };

  await test.step("logs in through the form", async () => {
    await loginThroughForm(page, fake.trucker);
    await waitForText(page, "Welcome back");
    await page.waitForTimeout(1500);
    await look("trucker home");
    await shot(page, "j03-trucker-1-home");
    expect(await screenText(page)).not.toMatch(/wallet|escrow|deliver|\bQR\b|payment|payout|earning|booking/i);
  });

  await test.step("creates a trip", async () => {
    await tap(page, /^Post Trip$/, { role: "button" });
    await waitForText(page, "Create Trip");
    await look("trucker create trip");
    // From and To: "Repeat Last Trip" fills the route of the last trip.
    // Picking another place from the suggestion list is NOT AUTOMATED (BUG-L02).
    await tap(page, /^Repeat Last Trip/, { role: "button" });
    await page.waitForTimeout(600);
    await tap(page, /^Departure Date/, { role: "button" });
    await waitForText(page, "Select date");
    await shot(page, "j03-trucker-2-date-picker");
    // The last selectable day shown is always in the future.
    await tap(page, /^\d+, \w+, \w+ \d+, \d{4}$/, { role: "button", nth: -1 });
    await tap(page, /^OK$/, { role: "button" });
    await typeInto(page, /Capacity \(kg\)/, "3000");
    await typeInto(page, /Price per 100 kg/, "140");
    await typeInto(page, /Vehicle Plate/, "3-AA-54321");
    await typeInto(page, /Vehicle Description/, "Isuzu NPR 3.5 t");
    await shot(page, "j03-trucker-3-create-trip");
    await tap(page, /^Save$/, { role: "button" });
    await expect
      .poll(() => fake.syncOps("trip", fake.trucker.displayName).length, { timeout: 30_000 })
      .toBe(1);
    const { op, result } = fake.syncOps("trip")[0];
    expect(result.status, JSON.stringify(result)).toBe("success");
    expect(op.data).toMatchObject({
      truckerId: fake.trucker.userId,
      fromWoreda: "Bishoftu",
      toWoreda: "Addis Ababa",
      pricePerQuintal: 140,
    });
  });

  await test.step("My Trips shows only own trips, no bookings section", async () => {
    await page.waitForTimeout(1500);
    await goTo(page, "/trips");
    const trips = await waitForText(page, /Bishoftu → Addis Ababa/);
    await look("trucker my trips");
    await shot(page, "j03-trucker-4-my-trips");
    expect((trips.match(/Bishoftu → Addis Ababa/g) ?? []).length).toBeGreaterThanOrEqual(2);
    expect(trips).not.toMatch(/Girma|Adama → Addis Ababa/);
    expect(trips).not.toMatch(/booking/i);
    // The tabs are All, Open, Closed: no state a Lite trip cannot reach.
    expect(trips).toMatch(/^Closed/m);
    expect(trips).not.toMatch(/In Transit|Delivered/);
    // Open the first trip: the detail has no bookings section either.
    await tap(page, /Bishoftu → Addis Ababa/, { nth: 0 });
    await page.waitForTimeout(2000);
    const detail = await screenText(page);
    await look("trucker trip detail");
    await shot(page, "j03-trucker-5-trip-detail");
    expect(detail).not.toMatch(/booking|booked by|deliver|escrow|\bQR\b/i);
    if (/^Back$/m.test(detail)) await tap(page, /^Back/, { role: "button" });
  });

  await test.step("no way to see crops or other truckers' trips", async () => {
    for (const route of ["/my-crops", "/find-crops", "/listings", "/marketplace", "/orders", "/payments", "/deliveries"]) {
      await goTo(page, route);
      const text = await screenText(page);
      seen.push(text);
      expect(text, `route ${route} as a trucker`).not.toMatch(/Teff|Maize|Abebe|Chaltu|^Find Crops$|Escrow|Deliveries|^Requests$/m);
    }
    await goTo(page, "/messages");
    await look("trucker messages (empty)");
    await goTo(page, "/profile");
    await look("trucker profile");

    const everything = seen.join("\n");
    expect(everything).not.toMatch(/Girma/);
    expect(everything).not.toMatch(/Chaltu|Abebe|Maize|Teff/);
    const calls = fake.log.filter((c) => c.who === fake.trucker.displayName);
    expect(calls.filter((c) => c.path.startsWith("/crops"))).toEqual([]);
    for (const c of calls.filter((c) => c.path === "/trips")) {
      expect(c.query.truckerId, "a trucker's trip read names their own id").toBe(fake.trucker.userId);
    }
  });
});
