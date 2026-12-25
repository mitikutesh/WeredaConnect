import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";
import type { Page } from "@playwright/test";

const TEFF = "c0000001-0000-4000-8000-000000000001";

async function send(page: Page, text: string): Promise<void> {
  await typeInto(page, /Type a message/, text);
  await tap(page, /^Send$/, { role: "button" });
  await waitForText(page, new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\n\\d\\d:\\d\\d`, "m"));
}

/**
 * Waits for a message from the other side on the thread that is already
 * open. The open thread refreshes every 20 seconds (and right after a send),
 * so the reply must show within 30 s with no tap at all.
 */
async function seeIncoming(page: Page, text: string): Promise<void> {
  await waitForText(page, text, 30_000);
}

/**
 * Journey 7: chat on a request thread (buyer and farmer), a thread started
 * from a trip (buyer and trucker), and a message with a phone number, which
 * Lite lets through unmasked (lite-mode.md section 5).
 */
test("J7 chat: request thread, trip thread, phone numbers go through", async ({ fake, openAs }) => {
  const order = fake.addOrder({ crop: fake.crops.get(TEFF)!, quantity: 300 });
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  const farmer = await openAs(fake.farmer, { viewport: TALL });
  const trucker = await openAs(fake.trucker, { viewport: TALL });

  await test.step("buyer writes on the request thread", async () => {
    await goTo(buyer, `/orders/${order.orderId}`);
    await tap(buyer, /^Message Abebe Kebede$/, { role: "button" });
    await waitForText(buyer, "No messages yet");
    await recordWording(buyer, "chat (request thread, empty)");
    await send(buyer, "Selam Abebe, is the teff still there?");
    await shot(buyer, "j07-1-buyer-writes");
    const sent = fake.syncOps("message", fake.buyer.displayName);
    expect(sent).toHaveLength(1);
    expect(sent[0].result.status, JSON.stringify(sent[0].result)).toBe("success");
    expect(sent[0].op.data).toMatchObject({ contextType: "order", contextId: order.orderId, recipientId: fake.farmer.userId });
  });

  await test.step("farmer finds the thread, reads and replies with a phone number", async () => {
    await goTo(farmer, "/messages");
    const list = await waitForText(farmer, /Meron Alemu/);
    await recordWording(farmer, "farmer messages list");
    await shot(farmer, "j07-2-farmer-messages");
    expect(list).toContain("Selam Abebe, is the teff still there?");
    await tap(farmer, /Meron Alemu/, { nth: 0 });
    await waitForText(farmer, /Selam Abebe, is the teff still there\?\n\d\d:\d\d/);
    await send(farmer, "Yes it is. Call my brother on 0911223344");
    await recordWording(farmer, "chat (request thread)");
    await shot(farmer, "j07-3-farmer-replies");
    const reply = fake.syncOps("message", fake.farmer.displayName)[0];
    expect(reply.result.status).toBe("success");
    // The number is stored and returned as typed: Lite does not mask.
    expect(JSON.stringify(fake.messages.at(-1))).toContain("Yes it is. Call my brother on 0911223344");
  });

  await test.step("both sides see both messages", async () => {
    await seeIncoming(buyer, "Call my brother on 0911223344");
    const b = await screenText(buyer);
    expect(b).toContain("Selam Abebe, is the teff still there?");
    expect(b).toContain("Yes it is. Call my brother on 0911223344");
    expect(b).not.toMatch(/\*\*\*|hidden|removed/i);
    await shot(buyer, "j07-4-buyer-sees-both");
    const f = await screenText(farmer);
    expect(f).toContain("Selam Abebe, is the teff still there?");
    expect(f).toContain("Yes it is. Call my brother on 0911223344");
    await tap(buyer, /^Back$/, { role: "button" });
    await tap(buyer, /^Back$/, { role: "button" });
  });

  await test.step("buyer starts a thread from a trip", async () => {
    await goTo(buyer, "/trips");
    await tap(buyer, /Trucker: Tadesse Worku/);
    await tap(buyer, /^Send a message$/, { role: "button" });
    await waitForText(buyer, "Type a message");
    await recordWording(buyer, "chat (trip thread, empty)");
    await send(buyer, "Can you carry 3 quintals on Saturday? My number is +251911000111");
    await shot(buyer, "j07-5-buyer-trip-thread");
    const sent = fake.syncOps("message", fake.buyer.displayName).at(-1)!;
    expect(sent.result.status, JSON.stringify(sent.result)).toBe("success");
    expect(sent.op.data).toMatchObject({ contextType: "trip", recipientId: fake.trucker.userId });
  });

  await test.step("trucker sees it and replies, buyer sees the reply", async () => {
    await tap(trucker, /^Messages$/, { role: "button" });
    const list = await waitForText(trucker, /Meron Alemu/);
    await recordWording(trucker, "trucker messages list");
    await shot(trucker, "j07-6-trucker-messages");
    expect(list).toContain("+251911000111");
    await tap(trucker, /Meron Alemu/, { nth: 0 });
    await waitForText(trucker, /My number is \+251911000111\n\d\d:\d\d/);
    await send(trucker, "Yes, 140 birr per quintal. I leave at 6.");
    await recordWording(trucker, "chat (trip thread)");
    await shot(trucker, "j07-7-trucker-replies");
    await seeIncoming(buyer, "I leave at 6.");
    await shot(buyer, "j07-8-buyer-sees-trucker-reply");
    // The trucker's reads never touch crops, the farmer's never touch trips.
    expect(fake.log.filter((c) => c.who === fake.trucker.displayName && c.path.startsWith("/crops"))).toEqual([]);
    expect(fake.log.filter((c) => c.who === fake.farmer.displayName && c.path.startsWith("/trips"))).toEqual([]);
  });
});
