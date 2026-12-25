import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording, l10n } from "../helpers/lite-wording";

/**
 * Journey 13: with the API unreachable the app says so plainly for the
 * reveal and for sending a request, and does not crash.
 */
test("J13 offline: reveal and send request say so plainly", async ({ fake, openAs }) => {
  const buyer = await openAs(fake.buyer, { viewport: TALL });
  const errors: string[] = [];
  buyer.on("pageerror", (e) => errors.push(String(e)));

  await tap(buyer, /^Teff ·/, { role: "button" });
  await waitForText(buyer, "Call the farmer");
  fake.offline = true;

  await test.step("Call with no network: says a connection is needed the first time", async () => {
    await tap(buyer, /^Call the farmer$/, { role: "button" });
    await buyer.waitForTimeout(800);
    if ((await screenText(buyer)).includes("Before you call")) {
      await tap(buyer, /^Show the number$/, { role: "button" });
    }
    const text = await waitForText(buyer, l10n("en", "liteContactOfflineFirst"));
    await recordWording(buyer, "reveal offline");
    await shot(buyer, "j13-1-reveal-offline");
    expect(text).not.toMatch(/\+2519|Exception|DioException|XMLHttpRequest/);
    await buyer.waitForTimeout(5000);
  });

  await test.step("Send request with no network: says so, nothing is sent", async () => {
    await tap(buyer, /^Send request$/, { role: "button" });
    await typeInto(buyer, /Quantity \(kg\)/, "300");
    await tap(buyer, /^Send request$/, { role: "button", nth: -1 });
    // An inline error above the button says so (it used to be a bar on top
    // of the button that a screen reader could not read: BUG-L04, fixed).
    const text = await waitForText(buyer, /internet|network|connection|offline/i);
    await recordWording(buyer, "send request offline");
    await shot(buyer, "j13-2-request-offline");
    expect(text).not.toMatch(/Exception|DioException|XMLHttpRequest/);
    // The form stays as it was, ready to send again.
    expect(text).toContain("36,000 ETB");
    expect(fake.orders.size).toBe(0);
  });

  await test.step("back online the app still works", async () => {
    fake.offline = false;
    const now = await screenText(buyer);
    if (/Estimated value/.test(now) && /^Send request$/m.test(now)) {
      await tap(buyer, /^Send request$/, { role: "button", nth: -1 });
      await waitForText(buyer, "Waiting for the farmer");
      expect(fake.orders.size).toBe(1);
    } else {
      await goTo(buyer, "/");
      await waitForText(buyer, /Teff ·/);
    }
    await shot(buyer, "j13-3-back-online");
    expect(errors, "no uncaught page error").toEqual([]);
  });
});
