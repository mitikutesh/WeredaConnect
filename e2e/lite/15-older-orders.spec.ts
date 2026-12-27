import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { screenText, waitForText, nodes } from "../helpers/flutter-semantics";
import { recordWording, findForbidden, l10n } from "../helpers/lite-wording";

const TEFF = "c0000001-0000-4000-8000-000000000001";
const MONEY = /escrow|telebirr|refund|payout|wallet|commission|\bPay\b|paid|funds|deliver|\bQR\b|ETB held/i;
const ACTIONS = /^(Accept|Decline|Reject|Cancel request|Mark as completed|Pay|Confirm|Dispute|Rate \w+)$|^Message |^Call /m;

/**
 * Contract 1.1.1: an order the full app took money for (`funded`, `delivered`)
 * is shown in Lite as an "Older order": read-only, a neutral note, no actions,
 * no contact, no money wording. Checked for the buyer and for the farmer, on
 * the card in the Requests tab and on the order's page.
 */
for (const who of ["buyer", "farmer"] as const) {
  test(`J15 older orders are read-only: ${who}`, async ({ fake, openAs }) => {
    const crop = fake.crops.get(TEFF)!;
    const funded = fake.addOrder({ crop, quantity: 300, status: "funded" });
    const delivered = fake.addOrder({ crop, quantity: 700, status: "delivered" });
    const user = who === "buyer" ? fake.buyer : fake.farmer;
    const page = await openAs(user, { viewport: TALL });

    await test.step("the cards in the Requests tab say Older order", async () => {
      await goTo(page, "/orders");
      const list = await waitForText(page, l10n("en", "liteOlderOrder"));
      await recordWording(page, `older orders list (${who})`);
      await shot(page, `j15-${who}-1-requests-tab`);
      expect((list.match(/Older order/g) ?? []).length).toBe(2);
      expect(list).not.toMatch(MONEY);
      expect(list).not.toMatch(/\+2519/);
      expect(findForbidden(list, "en", "older orders list")).toEqual([]);
      // No action button on a card: the only buttons are the bar, the header and the filters.
      const buttons = (await nodes(page)).filter((n) => n.role === "button").map((n) => n.label);
      expect(buttons.filter((b) => ACTIONS.test(b))).toEqual([]);
    });

    for (const [name, order] of [["funded", funded], ["delivered", delivered]] as const) {
      await test.step(`the ${name} order's page: note, no actions, no contact, no money wording`, async () => {
        await goTo(page, `/orders/${order.orderId}`);
        const detail = await waitForText(page, l10n("en", "liteOlderOrderNote"));
        await recordWording(page, `older order page (${who}, ${name})`);
        await shot(page, `j15-${who}-2-${name}-page`);
        expect(detail).not.toMatch(ACTIONS);
        expect(detail).not.toMatch(MONEY);
        expect(detail).not.toMatch(/\+2519/);
        expect(findForbidden(detail, "en", "older order page")).toEqual([]);
        const back = (await nodes(page)).find((n) => n.role === "button" && n.x < 80 && n.y < 80);
        if (back) await page.mouse.click(back.x + back.w / 2, back.y + back.h / 2);
        await page.waitForTimeout(600);
      });
    }

    // Nothing was written, and the fake would have refused it (ORDER_STATUS_NOT_AVAILABLE).
    expect(fake.syncOps("order")).toEqual([]);
    expect(fake.calls("POST", "/contact/reveal")).toEqual([]);
    expect(await screenText(page)).toBeTruthy();
  });
}
