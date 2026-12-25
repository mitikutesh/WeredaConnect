import { test, expect, shot, goTo, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText } from "../helpers/flutter-semantics";
import { recordWording, l10n } from "../helpers/lite-wording";
import type { Page } from "@playwright/test";

/** Brightness (0 to 255) of one screen pixel, read from a screenshot. */
async function luminanceAt(page: Page, x: number, y: number): Promise<number> {
  const png = await page.screenshot({ clip: { x, y, width: 1, height: 1 } });
  return page.evaluate(async (b64) => {
    const blob = await (await fetch(`data:image/png;base64,${b64}`)).blob();
    const bmp = await createImageBitmap(blob);
    const c = new OffscreenCanvas(1, 1).getContext("2d")!;
    c.drawImage(bmp, 0, 0);
    const [r, g, b] = c.getImageData(0, 0, 1, 1).data;
    return Math.round(0.299 * r + 0.587 * g + 0.114 * b);
  }, png.toString("base64"));
}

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
    // The app answers with a dark bar at the bottom of the screen that reads
    // "No internet connection" (screenshot j13-2). BUG-L04: the bar is drawn
    // but is not in the semantics tree, so its words cannot be read here and
    // a screen reader user hears nothing. The check below is on the pixels.
    await expect
      .poll(async () => luminanceAt(buyer, 30, 1367), { timeout: 8_000, intervals: [250] })
      .toBeLessThan(60);
    await shot(buyer, "j13-2-request-offline");
    const text = await screenText(buyer);
    await recordWording(buyer, "send request offline");
    test.info().annotations.push({
      type: "BUG-L04",
      description: `offline bar in the semantics tree: ${/internet|network|connection|offline/i.test(text)}`,
    });
    expect(text).not.toMatch(/Exception|DioException|XMLHttpRequest/);
    // The form stays as it was, ready to send again.
    expect(text).toContain("36,000 ETB");
    expect(fake.orders.size).toBe(0);
  });

  await test.step("back online the app still works", async () => {
    fake.offline = false;
    // The bar sits on top of the Send request button while it shows.
    await expect
      .poll(async () => luminanceAt(buyer, 30, 1367), { timeout: 15_000, intervals: [500] })
      .toBeGreaterThan(100);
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
