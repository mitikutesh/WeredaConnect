import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, waitForNoText, screenText } from "../helpers/flutter-semantics";
import { recordWording, l10n } from "../helpers/lite-wording";

const TEFF = "c0000001-0000-4000-8000-000000000001";

/**
 * Journey 10: the farmer blocks the buyer from the conversation menu. The
 * buyer's next message, Call on that farmer's crop and new request are each
 * refused with their own text. The farmer unblocks, and reports the buyer.
 */
test("J10 block, unblock and report", async ({ fake, openAs }) => {
  const order = fake.addOrder({ crop: fake.crops.get(TEFF)!, quantity: 200 });
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  const farmer = await openAs(fake.farmer, { viewport: TALL });

  await test.step("buyer writes, farmer opens the thread", async () => {
    await goTo(buyer, `/orders/${order.orderId}`);
    await tap(buyer, /^Message Abebe Kebede$/, { role: "button" });
    await typeInto(buyer, /Type a message/, "Selam, I want your teff");
    await tap(buyer, /^Send$/, { role: "button" });
    await waitForText(buyer, /Selam, I want your teff\n\d\d:\d\d/);
    await goTo(farmer, "/messages");
    await tap(farmer, /Meron Alemu/, { nth: 0 });
    await waitForText(farmer, /Selam, I want your teff\n\d\d:\d\d/);
  });

  await test.step("farmer blocks the buyer from the conversation menu, with a confirm", async () => {
    await tap(farmer, /^Show menu$/, { role: "button" });
    await shot(farmer, "j10-1-conversation-menu");
    await tap(farmer, /^Block user$/);
    const confirm = await waitForText(farmer, "This person will not be able to call or message you");
    await recordWording(farmer, "block confirm");
    await shot(farmer, "j10-2-block-confirm");
    expect(fake.farmer.blockedUserIds).toEqual([]);
    expect(confirm).toMatch(/^Cancel$/m);
    await tap(farmer, /^Block user$/, { role: "button", nth: -1 });
    await expect.poll(() => fake.farmer.blockedUserIds, { timeout: 20_000 }).toEqual([fake.buyer.userId]);
    await waitForText(farmer, "User blocked");
    await shot(farmer, "j10-3-blocked");
    const op = fake.syncOps("user_block", fake.farmer.displayName)[0];
    expect(op.result.status).toBe("success");
  });

  await test.step("buyer's next message shows the blocked reason", async () => {
    await typeInto(buyer, /Type a message/, "Are you there?");
    await tap(buyer, /^Send$/, { role: "button" });
    await expect
      .poll(() => fake.syncOps("message", fake.buyer.displayName).at(-1)?.result.message ?? "", { timeout: 20_000 })
      .toContain("MESSAGE_BLOCKED");
    const text = await waitForText(buyer, l10n("en", "liteMessageBlocked"));
    await recordWording(buyer, "message refused: blocked");
    await shot(buyer, "j10-4-buyer-message-blocked");
    expect(text).not.toMatch(/ApiException|MESSAGE_BLOCKED/);
    expect(text).not.toMatch(/Are you there\?\n\d\d:\d\d/);
    // BUG-L03 (fixed): the earlier messages stay on screen after a refusal.
    expect(text).toContain("Selam, I want your teff");
    await tap(buyer, /^Back$/, { role: "button" });
    await tap(buyer, /^Back$/, { role: "button" });
  });

  await test.step("buyer's Call on that farmer's crop shows the blocked text", async () => {
    await goTo(buyer, "/");
    await tap(buyer, /^Teff ·/, { role: "button" });
    await tap(buyer, /^Call the farmer$/, { role: "button" });
    if ((await screenText(buyer)).includes("Before you call") || (await buyer.waitForTimeout(800), (await screenText(buyer)).includes("Before you call"))) {
      await tap(buyer, /^Show the number$/, { role: "button" });
    }
    const text = await waitForText(buyer, l10n("en", "liteContactBlocked"));
    await shot(buyer, "j10-5-buyer-call-blocked");
    expect(text).not.toContain("+2519");
    expect(fake.calls("POST", "/contact/reveal").at(-1)).toMatchObject({ status: 403, response: { error: { code: "CONTACT_BLOCKED" } } });
    await waitForNoText(buyer, l10n("en", "liteContactBlocked"), 15_000);
  });

  await test.step("buyer's new request shows the ORDER_BLOCKED text", async () => {
    await tap(buyer, /^Send request$/, { role: "button" });
    await typeInto(buyer, /Quantity \(kg\)/, "100");
    await tap(buyer, /^Send request$/, { role: "button", nth: -1 });
    await expect
      .poll(() => fake.syncOps("order", fake.buyer.displayName).at(-1)?.result.message ?? "", { timeout: 20_000 })
      .toContain("ORDER_BLOCKED");
    const text = await waitForText(buyer, l10n("en", "liteOrderBlocked"));
    await recordWording(buyer, "request refused: blocked");
    await shot(buyer, "j10-6-buyer-request-blocked");
    expect(text).not.toMatch(/ApiException|ORDER_BLOCKED/);
    expect([...fake.orders.values()].filter((o) => o.buyerId === fake.buyer.userId)).toHaveLength(1);
  });

  await test.step("farmer unblocks", async () => {
    await tap(farmer, /^Show menu$/, { role: "button" });
    await tap(farmer, /^Unblock user$/);
    await expect.poll(() => fake.farmer.blockedUserIds, { timeout: 20_000 }).toEqual([]);
    await waitForText(farmer, "User unblocked");
    await shot(farmer, "j10-7-unblocked");
  });

  await test.step("farmer reports the buyer", async () => {
    await farmer.waitForTimeout(4500);
    await tap(farmer, /^Show menu$/, { role: "button" });
    await tap(farmer, /^Report user$/);
    const dialog = await waitForText(farmer, "Our team reviews every report");
    await recordWording(farmer, "report user");
    await shot(farmer, "j10-8-report-reasons");
    expect(dialog).toContain("Looks like a scam");
    await tap(farmer, /^Looks like a scam$/);
    await tap(farmer, /^Send report$/, { role: "button" });
    await expect.poll(() => fake.reports.size, { timeout: 20_000 }).toBe(1);
    await waitForText(farmer, "Thank you. Our team will review this report.");
    await shot(farmer, "j10-9-report-sent");
    expect([...fake.reports.values()][0]).toMatchObject({
      listingType: "user",
      listingId: fake.buyer.userId,
      reason: "scam",
      reporterId: fake.farmer.userId,
    });
  });
});
