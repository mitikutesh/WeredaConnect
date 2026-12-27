import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";

const TEFF = "c0000001-0000-4000-8000-000000000001";
const MONEY = /commission|escrow|refund|payout|wallet|telebirr|\bPay\b|Pay now|deliver/i;

/**
 * Journey 8: one side marks an accepted request as completed, both see
 * Completed, and each rates the other.
 */
test("J8 completion and rating", async ({ fake, openAs }) => {
  const order = fake.addOrder({ crop: fake.crops.get(TEFF)!, quantity: 400, status: "accepted" });
  const farmer = await openAs(fake.farmer, { viewport: TALL });
  const buyer = await openAs(fake.buyer, { viewport: TALL });

  await test.step("farmer marks the request as completed", async () => {
    await goTo(farmer, `/orders/${order.orderId}`);
    await tap(farmer, /^Mark as completed$/, { role: "button" });
    const confirm = await waitForText(farmer, "No money moves in the app");
    await recordWording(farmer, "mark completed confirm");
    await shot(farmer, "j08-1-confirm-completed");
    expect(confirm).toContain("Keep request");
    await tap(farmer, /^Mark as completed$/, { role: "button", nth: -1 });
    const done = await waitForText(farmer, "This deal is marked as completed");
    await recordWording(farmer, "farmer request detail (completed)");
    await shot(farmer, "j08-2-farmer-completed");
    expect(done).toMatch(/^Completed$/m);
    expect(done).not.toMatch(MONEY);
    const sent = fake.syncOps("order", fake.farmer.displayName).at(-1)!;
    expect(sent.result.status, JSON.stringify(sent.result)).toBe("success");
    expect(sent.op.data).toMatchObject({ status: "settled" });
    expect(fake.orders.get(order.orderId)!.status).toBe("settled");
  });

  await test.step("buyer sees Completed", async () => {
    await goTo(buyer, `/orders/${order.orderId}`);
    const done = await waitForText(buyer, "This deal is marked as completed");
    await recordWording(buyer, "buyer request detail (completed)");
    await shot(buyer, "j08-3-buyer-completed");
    expect(done).toMatch(/^Completed$/m);
    expect(done).not.toMatch(MONEY);
    expect(fake.notifications.some((n) => n.userId === fake.buyer.userId && n.type === "order_settled")).toBe(true);
  });

  await test.step("buyer rates the farmer", async () => {
    await tap(buyer, /^Rate farmer$/i, { role: "button" });
    await waitForText(buyer, "Submit Rating");
    await recordWording(buyer, "rating dialog");
    await tap(buyer, /^5 of 5 stars$/, { role: "button" });
    await typeInto(buyer, /Add a comment/, "Good teff, honest weight");
    await shot(buyer, "j08-4-buyer-rates");
    await tap(buyer, /^Submit Rating$/, { role: "button" });
    await expect.poll(() => fake.ratings.size, { timeout: 20_000 }).toBe(1);
    expect([...fake.ratings.values()][0]).toMatchObject({ raterId: fake.buyer.userId, rateeId: fake.farmer.userId, stars: 5 });
    await buyer.waitForTimeout(1500);
    const after = await screenText(buyer);
    await shot(buyer, "j08-5-buyer-rated");
    expect(after, "the rate button goes once the rating is in").not.toMatch(/^Rate farmer$/im);
  });

  await test.step("farmer rates the buyer", async () => {
    await tap(farmer, /^Rate buyer$/i, { role: "button" });
    await waitForText(farmer, "Submit Rating");
    await tap(farmer, /^4 of 5 stars$/, { role: "button" });
    await shot(farmer, "j08-6-farmer-rates");
    await tap(farmer, /^Submit Rating$/, { role: "button" });
    await expect.poll(() => fake.ratings.size, { timeout: 20_000 }).toBe(2);
    expect([...fake.ratings.values()][1]).toMatchObject({ raterId: fake.farmer.userId, rateeId: fake.buyer.userId, stars: 4 });
    for (const r of fake.syncOps("rating")) expect(r.result.status, JSON.stringify(r.result)).toBe("success");
  });
});
