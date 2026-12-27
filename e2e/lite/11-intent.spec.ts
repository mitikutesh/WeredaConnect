import { test, expect, shot, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";

const TEFF = "c0000001-0000-4000-8000-000000000001";

/**
 * Journey 11: the buyer creates a buying intent, sees the matching crops with
 * no commission in the estimate, and sends a request from a match, with no trip.
 */
test("J11 intent matching: matches, no commission, request with no trip", async ({ fake, openAs }) => {
  const buyer = await openAs(fake.buyer, { viewport: TALL });

  await test.step("creates an intent", async () => {
    await tap(buyer, /^New Buying Intent$/, { role: "button" });
    await waitForText(buyer, "What do you need?");
    await recordWording(buyer, "intent form");
    await shot(buyer, "j11-1-intent-form");
    await tap(buyer, /^Teff$/, { role: "button" });
    await typeInto(buyer, /Quantity needed/, "500");
    await typeInto(buyer, /Maximum price/, "130");
    await tap(buyer, /^Find Matches$/, { role: "button" });
  });

  await test.step("sees the matching crop, estimate without commission, no trip offered", async () => {
    const matches = await waitForText(buyer, "Matches for Teff");
    await waitForText(buyer, /Abebe Kebede, Bishoftu/);
    const text = await screenText(buyer);
    await recordWording(buyer, "intent matches");
    await shot(buyer, "j11-2-matches");
    expect(matches).toBeTruthy();
    expect(text).toContain("1 match found");
    expect(text).toContain("Estimated value\n60,000 ETB");
    expect(text).not.toMatch(/commission|service fee|platform fee|escrow|transport cost|total to pay/i);
    expect(text).not.toMatch(/Tadesse|Girma|trucker|trip/i);
    expect(text).not.toMatch(/Maize|Chaltu/);
    await expect.poll(() => fake.intents.size, { timeout: 20_000 }).toBe(1);
    const saved = fake.syncOps("buyer_intent", fake.buyer.displayName)[0];
    expect(saved.result.status, JSON.stringify(saved.result)).toBe("success");
    // Matching runs on the device from the two public lists: no match route.
    expect(fake.unhandled.filter((u) => /match/.test(u))).toEqual([]);
  });

  await test.step("sends a request from the match, with no trip", async () => {
    await tap(buyer, /^Send request$/, { role: "button" });
    const form = await waitForText(buyer, "Estimated value");
    await recordWording(buyer, "send request (from a match)");
    await shot(buyer, "j11-3-request-from-match");
    expect(form).not.toMatch(/commission|escrow|trip|trucker/i);
    // The quantity comes from the intent; type it if the form starts empty.
    if (!/60,000 ETB/.test(form)) await typeInto(buyer, /Quantity \(kg\)/, "500");
    await waitForText(buyer, "60,000 ETB");
    await tap(buyer, /^Send request$/, { role: "button", nth: -1 });
    const detail = await waitForText(buyer, "Waiting for the farmer");
    await shot(buyer, "j11-4-request-sent");
    const sent = fake.syncOps("order", fake.buyer.displayName);
    expect(sent).toHaveLength(1);
    expect(sent[0].result.status, JSON.stringify(sent[0].result)).toBe("success");
    expect(sent[0].op.data).toMatchObject({ listingId: TEFF, quantity: 500 });
    expect(sent[0].op.data?.tripId ?? null).toBeNull();
    expect(detail).not.toMatch(/commission|escrow|\bPay\b/i);
  });

  await test.step("sending a request does not mark the wanted crop as found", async () => {
    await buyer.waitForTimeout(2500);
    const writes = fake.syncOps("buyer_intent", fake.buyer.displayName);
    expect(writes.map((w) => w.op.data?.status ?? "active").filter((st) => st === "fulfilled")).toEqual([]);
    const intent = [...fake.intents.values()][0];
    expect(intent.status ?? "active").not.toBe("fulfilled");
    console.log("INTENT WRITES " + JSON.stringify(writes.map((w) => [w.op.action, w.op.data?.status])));
  });
});
