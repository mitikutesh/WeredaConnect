import { test, expect, shot, goTo, loginThroughForm, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText, pickPlace } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";

/**
 * Journey 2: the farmer logs in, sees no money, wallet, escrow, delivery or
 * QR tile, creates a crop listing, sees only their own crops (the second
 * farmer's crop appears nowhere) and has no way to see trips.
 */
test("J2 farmer: home, create a listing, own crops only, no trips", async ({ fake, openAs }) => {
  // The browser gives the farm's position (Bishoftu): picking a place from
  // the list cannot be driven with semantics on (BUG-L02).
  const page = await openAs(null, {
    viewport: TALL,
    geolocation: { latitude: 8.7525, longitude: 38.9785 },
  });
  const seen: string[] = [];
  const look = async (name: string) => {
    seen.push(await screenText(page));
    await recordWording(page, name);
  };

  await test.step("logs in through the form", async () => {
    await loginThroughForm(page, fake.farmer);
    await waitForText(page, "Welcome back");
    await page.waitForTimeout(1500);
    expect(fake.calls("POST", "/auth/login")[0]?.status).toBe(200);
  });

  await test.step("home shows no money, wallet, escrow, delivery or QR tile", async () => {
    const home = await screenText(page);
    await look("farmer home");
    await shot(page, "j02-farmer-1-home");
    expect(home).toContain("My Crops");
    expect(home).toContain("New requests");
    expect(home).not.toMatch(/wallet|escrow|deliver|\bQR\b|payment|payout|earning|ETB|in transit/i);
  });

  await test.step("creates a crop listing", async () => {
    await tap(page, /^Sell Crops$/, { role: "button" });
    await waitForText(page, "Create Listing");
    await look("farmer create listing");
    await tap(page, /^Wheat$/, { role: "button" });
    // Two photos through the browser's file dialog (the web gallery picker).
    for (const name of ["pile.jpg", "grain.jpg"]) {
      const jpeg = await page.screenshot({ type: "jpeg", quality: 60, clip: { x: 0, y: 0, width: 390, height: 300 } });
      const chooser = page.waitForEvent("filechooser");
      await tap(page, /^From gallery$/, { role: "button" });
      await (await chooser).setFiles({ name, mimeType: "image/jpeg", buffer: jpeg });
      await page.waitForTimeout(1200);
    }
    await waitForText(page, "2 of 4");
    await typeInto(page, /Quantity \(kg\)/, "3000");
    await typeInto(page, /Price \(ETB\/kg\)/, "55");
    await waitForText(page, "GPS Captured");
    await pickPlace(page, /Wereda|Location/, "Bishoftu");
    await typeInto(page, /Description/, "Clean wheat, dry, in 100 kg sacks");
    await shot(page, "j02-farmer-2-create-listing");
    await tap(page, /^Save$/, { role: "button" });
    await expect
      .poll(() => fake.syncOps("crop_listing", fake.farmer.displayName).length, { timeout: 30_000 })
      .toBe(1);
    const { op, result } = fake.syncOps("crop_listing")[0];
    expect(result.status, JSON.stringify(result)).toBe("success");
    expect(op.data).toMatchObject({ cropType: "wheat", pricePerKg: 55, farmerId: fake.farmer.userId });
  });

  await test.step("My Crops shows only own crops", async () => {
    await page.waitForTimeout(1500);
    if (!(await screenText(page)).includes("Only you see your listings")) {
      await tap(page, /^My Crops$/, { role: "button", nth: -1 });
    }
    const mine = await waitForText(page, /Wheat/);
    await look("farmer my crops");
    await shot(page, "j02-farmer-3-my-crops");
    expect(mine).toContain("Teff");
    expect(mine).toContain("Wheat");
    expect(mine).toContain("Only you see your listings here");
  });

  await test.step("no way to see trips or other farmers' crops", async () => {
    for (const route of ["/trips", "/find-crops", "/listings", "/marketplace", "/payments", "/deliveries"]) {
      await goTo(page, route);
      const text = await screenText(page);
      seen.push(text);
      expect(text, `route ${route} as a farmer`).not.toMatch(/Tadesse|Girma|Every open trip|^Find Crops$|Escrow|Deliveries/m);
    }
    await goTo(page, "/orders");
    await look("farmer requests (empty)");
    await goTo(page, "/messages");
    await look("farmer messages (empty)");
    await goTo(page, "/profile");
    await look("farmer profile");
    await shot(page, "j02-farmer-4-profile");
    await goTo(page, "/settings");
    await look("farmer settings");

    // Nothing of the second farmer on any screen, and no trip read at all.
    const everything = seen.join("\n");
    expect(everything).not.toMatch(/Chaltu/);
    expect(everything).not.toMatch(/Maize\n(Adama|Bishoftu)/);
    expect(everything).not.toMatch(/Tadesse|Girma/);
    const farmerCalls = fake.log.filter((c) => c.who === fake.farmer.displayName);
    expect(farmerCalls.filter((c) => c.path.startsWith("/trips"))).toEqual([]);
    for (const c of farmerCalls.filter((c) => c.path === "/crops")) {
      expect(c.query.farmerId, "a farmer's crop read names their own id").toBe(fake.farmer.userId);
    }
    expect(farmerCalls.filter((c) => c.status >= 400).map((c) => `${c.method} ${c.path} ${c.status}`)).toEqual(
      // The profile screen reads the reputation route, which the fake does not implement
      // (the Lite server has it; see expectedUnhandled in helpers/lite-fake-api.ts).
      farmerCalls.filter((c) => c.path === "/reputation/me").map((c) => `${c.method} ${c.path} ${c.status}`),
    );
  });
});
