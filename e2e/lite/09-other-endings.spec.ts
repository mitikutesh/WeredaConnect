import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";

const TEFF = "c0000001-0000-4000-8000-000000000001";

/**
 * Journey 9: the other endings. A declined request, a request cancelled while
 * it waits, and one cancelled after the accept. A closed request offers no
 * Call and its thread refuses a new message with a Lite-worded reason.
 */
test("J9 farmer declines: closed request has no Call and refuses a message", async ({ fake, openAs }) => {
  const order = fake.addOrder({ crop: fake.crops.get(TEFF)!, quantity: 200 });
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  const farmer = await openAs(fake.farmer, { viewport: TALL });

  // A thread exists before the request is closed, and stays open on the
  // buyer's screen while the farmer declines.
  await goTo(buyer, `/orders/${order.orderId}`);
  await tap(buyer, /^Message Abebe Kebede$/, { role: "button" });
  await typeInto(buyer, /Type a message/, "Can you do 110 birr?");
  await tap(buyer, /^Send$/, { role: "button" });
  await waitForText(buyer, /Can you do 110 birr\?\n\d\d:\d\d/);

  await test.step("farmer declines with a reason", async () => {
    await goTo(farmer, `/orders/${order.orderId}`);
    await tap(farmer, /^Reject$/, { role: "button" });
    await waitForText(farmer, "Why are you declining?");
    await recordWording(farmer, "decline reasons");
    await shot(farmer, "j09-1-decline-reasons");
    await tap(farmer, /^The price doesn't work$/, { role: "button" });
    await expect.poll(() => fake.orders.get(order.orderId)!.status, { timeout: 20_000 }).toBe("rejected");
    const closed = await waitForText(farmer, /^Rejected$/m);
    await recordWording(farmer, "farmer request detail (rejected)");
    await shot(farmer, "j09-2-farmer-declined");
    expect(closed).not.toMatch(/Call Meron Alemu|^Accept$/m);
  });

  await test.step("a message sent from the still-open thread is refused by the server, with a clear reason", async () => {
    await typeInto(buyer, /Type a message/, "Please think again");
    await tap(buyer, /^Send$/, { role: "button" });
    await expect
      .poll(() => fake.syncOps("message", fake.buyer.displayName).at(-1)?.result.message ?? "", { timeout: 20_000 })
      .toContain("MESSAGE_CONTACT_LOCKED");
    await buyer.waitForTimeout(2000);
    const text = await screenText(buyer);
    await recordWording(buyer, "closed thread refusal (server)");
    await shot(buyer, "j09-3-message-refused-by-server");
    expect(text).toMatch(/closed/i);
    expect(text).not.toMatch(/Please think again\n\d\d:\d\d/);
    // BUG-L03: the raw exception text is shown and the thread's history is gone.
    expect.soft(text, "BUG-L03: the refusal reads as plain words, not an exception").not.toMatch(/ApiException|MESSAGE_CONTACT_LOCKED/);
    expect.soft(text, "BUG-L03: the earlier messages stay on screen").toContain("Can you do 110 birr?");
    expect(text).not.toMatch(/delivery|escrow|payment/i);
    await tap(buyer, /^Back$/, { role: "button" });
    await tap(buyer, /^Back$/, { role: "button" });
  });

  await test.step("buyer sees it declined: no Call, no Message, no number", async () => {
    await goTo(buyer, "/orders");
    await goTo(buyer, `/orders/${order.orderId}`);
    const closed = await waitForText(buyer, "The farmer declined this request.");
    await recordWording(buyer, "buyer request detail (rejected)");
    await shot(buyer, "j09-4-buyer-sees-declined");
    expect(closed).not.toMatch(/Call Abebe Kebede|\+2519|Cancel request|Mark as completed/);
    const read = fake.calls("GET", `/orders/${order.orderId}`, fake.buyer.displayName).at(-1);
    if (read) expect(JSON.stringify(read.response)).not.toContain("+2519");
  });

  await test.step("the closed thread has no message field, only the reason", async () => {
    await goTo(buyer, "/messages");
    await tap(buyer, /Abebe Kebede/, { nth: 0 });
    const text = await waitForText(buyer, "Contact is closed for this conversation.");
    await recordWording(buyer, "closed thread");
    await shot(buyer, "j09-4b-closed-thread");
    expect(text).not.toContain("Type a message");
    expect(text).not.toMatch(/^Contact$/m);
    expect(text).not.toMatch(/delivery|escrow|payment/i);
  });
});

test("J9 buyer cancels a waiting request", async ({ fake, openAs }) => {
  const order = fake.addOrder({ crop: fake.crops.get(TEFF)!, quantity: 200 });
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  await goTo(buyer, `/orders/${order.orderId}`);
  await tap(buyer, /^Cancel request$/, { role: "button" });
  const dialog = await waitForText(buyer, "This cannot be undone");
  await recordWording(buyer, "cancel request confirm");
  await shot(buyer, "j09-5-cancel-confirm");
  expect(dialog).not.toMatch(/refund|fee|escrow|ETB/i);
  await tap(buyer, /^Cancel request$/, { role: "button", nth: -1 });
  await expect.poll(() => fake.orders.get(order.orderId)!.status, { timeout: 20_000 }).toBe("cancelled");
  const closed = await waitForText(buyer, /^Cancelled$/m);
  await recordWording(buyer, "buyer request detail (cancelled)");
  await shot(buyer, "j09-6-buyer-cancelled");
  expect(closed).not.toMatch(/Call Abebe Kebede|\+2519|refund|fee/i);
  expect(fake.notifications.some((n) => n.userId === fake.farmer.userId && /cancel/i.test(JSON.stringify(n)))).toBe(true);
});

test("J9 farmer cancels after the accept", async ({ fake, openAs }) => {
  const order = fake.addOrder({ crop: fake.crops.get(TEFF)!, quantity: 200, status: "accepted" });
  const farmer = await openAs(fake.farmer, { viewport: TALL });
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  await goTo(farmer, `/orders/${order.orderId}`);
  await waitForText(farmer, /Call Meron Alemu/);
  await shot(farmer, "j09-7-farmer-accepted-before-cancel");
  await tap(farmer, /^Cancel request$/, { role: "button" });
  await waitForText(farmer, "This cannot be undone");
  await tap(farmer, /^Cancel request$/, { role: "button", nth: -1 });
  await expect.poll(() => fake.orders.get(order.orderId)!.status, { timeout: 20_000 }).toBe("cancelled");
  const closed = await waitForText(farmer, /^Cancelled$/m);
  await recordWording(farmer, "farmer request detail (cancelled)");
  await shot(farmer, "j09-8-farmer-cancelled");
  expect(closed).not.toMatch(/Call Meron Alemu|\+2519/);

  await goTo(buyer, `/orders/${order.orderId}`);
  const seen = await waitForText(buyer, /^Cancelled$/m);
  await shot(buyer, "j09-9-buyer-sees-cancelled");
  expect(seen).not.toMatch(/Call Abebe Kebede|\+2519|refund|fee/i);
  const read = fake.calls("GET", `/orders/${order.orderId}`, fake.buyer.displayName).at(-1);
  if (read) expect(JSON.stringify(read.response)).not.toContain("+2519");
});
