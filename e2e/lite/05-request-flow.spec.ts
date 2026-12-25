import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { closeContactSheet, tap, typeInto, waitForText, waitForNoText, screenText, dump } from "../helpers/flutter-semantics";
import { recordWording, l10n } from "../helpers/lite-wording";

const P = async (page: import("@playwright/test").Page, name: string) =>
  console.log(`\n=== ${name}\n` + (await dump(page)).split("\n").filter((l) => !/\[button\] "(Home|My Crops|Requests|Sell Crops|Market|Messages|New Buying Intent)" @/.test(l)).map((l) => l.replace(/ @\d+,\d+ \d+x\d+/, "")).join("\n"));

const TEFF = "c0000001-0000-4000-8000-000000000001";
const MONEY = /commission|escrow|refund|payout|wallet|telebirr|\bPay\b|Pay now|payment method|transport cost|deliver/i;

/**
 * Journeys 5 and 6 share one request, so they run as one test:
 * 5. the buyer sends a request from the crop and lands on its detail;
 * 6. the farmer sees it (inbox and Requests tab), accepts, and both then read
 *    each other's number from the request.
 */
test("J5 + J6 buyer sends a request, farmer accepts, phones open on accept", async ({ fake, openAs }) => {
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  const farmer = await openAs(fake.farmer, { viewport: TALL });
  let orderId = "";

  await test.step("J5 buyer: Send request from the crop (no commission, no escrow, no trip picker)", async () => {
    await tap(buyer, /^Teff ·/, { role: "button" });
    await tap(buyer, /^Send request$/, { role: "button" });
    await waitForText(buyer, "Estimated value");
    await typeInto(buyer, /Quantity \(kg\)/, "500");
    const form = await waitForText(buyer, "60,000 ETB");
    await recordWording(buyer, "send request");
    await shot(buyer, "j05-1-send-request");
    expect(form).toContain(l10n("en", "liteSendRequestNote"));
    expect(form).toContain(l10n("en", "liteDisclaimer"));
    expect(form).not.toMatch(MONEY);
    // No trip picker and no drop-off place: a request names no trip.
    expect(form).not.toMatch(/trip|trucker|drop-?off/i);
    await tap(buyer, /^Send request$/, { role: "button", nth: -1 });
  });

  await test.step("J5 buyer: lands on the request detail, status waiting", async () => {
    const detail = await waitForText(buyer, "Waiting for the farmer");
    await recordWording(buyer, "buyer request detail (waiting)");
    await shot(buyer, "j05-2-request-detail-waiting");
    const sent = fake.syncOps("order", fake.buyer.displayName);
    expect(sent).toHaveLength(1);
    expect(sent[0].result.status).toBe("success");
    expect(sent[0].op.data).toMatchObject({ listingId: TEFF, quantity: 500, pricePerUnit: 120, status: "created" });
    expect(sent[0].op.data).not.toHaveProperty("tripId");
    orderId = sent[0].op.entityId;
    expect(detail).toContain(l10n("en", "liteRequestCreatedBuyerNote"));
    expect(detail).toMatch(/Message Abebe Kebede/);
    expect(detail).toMatch(/Call Abebe Kebede/);
    expect(detail).toContain("Cancel request");
    expect(detail).not.toMatch(MONEY);
    expect(detail).not.toMatch(/\+2519/);
  });

  await test.step("J5 buyer: Call on a waiting request goes through the reveal", async () => {
    await tap(buyer, /^Call Abebe Kebede$/, { role: "button" });
    await waitForText(buyer, "Before you call");
    expect(fake.calls("POST", "/contact/reveal")).toHaveLength(0);
    await tap(buyer, /^Show the number$/, { role: "button" });
    await waitForText(buyer, "+251900100001");
    await shot(buyer, "j05-3-call-through-reveal");
    const reveal = fake.calls("POST", "/contact/reveal");
    expect(reveal).toHaveLength(1);
    expect(reveal[0].body).toEqual({ listingType: "crop", listingId: TEFF });
    // The order itself carries no phone while it waits.
    const read = fake.calls("GET", `/orders/${orderId}`, fake.buyer.displayName).at(-1);
    expect((read?.response as { order: Record<string, unknown> }).order.farmerPhone ?? null).toBeNull();
    await closeContactSheet(buyer);
  });

  await test.step("J6 farmer: sees the request on home, in the inbox and in the Requests tab", async () => {
    await goTo(farmer, "/");
    await farmer.reload();
    const { enableSemantics } = await import("../helpers/flutter-semantics");
    await farmer.waitForSelector("flutter-view");
    await enableSemantics(farmer);
    const home = await waitForText(farmer, "Answer the new request");
    await recordWording(farmer, "farmer home with a new request");
    await shot(farmer, "j06-1-farmer-home-action-needed");
    expect(home).toMatch(/New requests\n1/);
    await tap(farmer, /^Notifications$/, { role: "button" });
    const inbox = await waitForText(farmer, "Meron Alemu wants your crop");
    await recordWording(farmer, "farmer notifications");
    await shot(farmer, "j06-2-farmer-inbox");
    expect(inbox).toContain("New request");
    await tap(farmer, /^Scrim$/);
    await goTo(farmer, "/orders");
    const list = await waitForText(farmer, /Meron Alemu/);
    await recordWording(farmer, "farmer requests list");
    await shot(farmer, "j06-3-farmer-requests-tab");
    expect(list).toContain("Waiting for your answer");
    expect(list).not.toMatch(MONEY);
    await tap(farmer, /Meron Alemu/, { nth: 0 });
  });

  await test.step("J6 farmer: the open request offers Accept, Decline and Message, no Call yet", async () => {
    const detail = await waitForText(farmer, "Calling opens once you accept");
    await recordWording(farmer, "farmer request detail (waiting)");
    await shot(farmer, "j06-4-farmer-request-waiting");
    expect(detail).toMatch(/^Accept$/m);
    expect(detail).toMatch(/^(Reject|Decline)$/m);
    expect(detail).toMatch(/Message Meron Alemu/);
    expect(detail).not.toMatch(/Call Meron Alemu/);
    expect(detail).not.toMatch(/\+2519/);
    expect(detail).not.toMatch(MONEY);
    const read = fake.calls("GET", `/orders/${orderId}`, fake.farmer.displayName).at(-1);
    if (read) expect((read.response as { order: Record<string, unknown> }).order.buyerPhone ?? null).toBeNull();
  });

  await test.step("J6 farmer: accepts, Call then shows the buyer's number", async () => {
    await tap(farmer, /^Accept$/, { role: "button" });
    await farmer.waitForTimeout(1500);
    // A confirm step, if the app asks for one.
    const maybe = await screenText(farmer);
    if (/^(Confirm|Yes|Accept request)$/m.test(maybe)) {
      await tap(farmer, /^(Confirm|Yes|Accept request)$/, { role: "button", nth: -1 });
    }
    await expect.poll(() => fake.orders.get(orderId)?.status, { timeout: 20_000 }).toBe("accepted");
    const accepted = await waitForText(farmer, /Call Meron Alemu/);
    await recordWording(farmer, "farmer request detail (accepted)");
    await shot(farmer, "j06-5-farmer-request-accepted");
    expect(accepted).not.toMatch(MONEY);
    const before = fake.calls("POST", "/contact/reveal").length;
    await tap(farmer, /^Call Meron Alemu$/, { role: "button" });
    const sheet = await waitForText(farmer, "+251900100003");
    await recordWording(farmer, "contact sheet (buyer)");
    await shot(farmer, "j06-6-farmer-sees-buyer-number");
    expect(sheet).not.toContain("Before you call");
    // A seller never calls the reveal route: the number came with the order.
    expect(fake.calls("POST", "/contact/reveal").length).toBe(before);
    await closeContactSheet(farmer);
  });

  await test.step("J6 buyer: the accepted request shows the farmer's number from the request", async () => {
    await tap(buyer, /^Back$/, { role: "button" });
    await goTo(buyer, "/orders");
    await waitForText(buyer, /Abebe Kebede/);
    await recordWording(buyer, "buyer requests list");
    await shot(buyer, "j06-7-buyer-requests-tab");
    await tap(buyer, /Abebe Kebede/, { nth: 0 });
    const detail = await waitForText(buyer, /Accepted|accepted/);
    await recordWording(buyer, "buyer request detail (accepted)");
    await shot(buyer, "j06-8-buyer-request-accepted");
    expect(detail).not.toMatch(MONEY);
    const read = fake.calls("GET", `/orders`, fake.buyer.displayName).filter((c) => JSON.stringify(c.response).includes("+251900100001"));
    expect(read.length, "an accepted order carries the farmer's phone to the buyer").toBeGreaterThan(0);
    const before = fake.calls("POST", "/contact/reveal").length;
    await tap(buyer, /^Call Abebe Kebede$/, { role: "button" });
    await waitForText(buyer, "+251900100001");
    await shot(buyer, "j06-9-buyer-sees-farmer-number");
    expect(fake.calls("POST", "/contact/reveal").length).toBe(before);
    await closeContactSheet(buyer);
    await P(buyer, "buyer accepted detail");
  });
});
