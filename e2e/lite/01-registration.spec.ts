import { test, expect, shot, TALL } from "../helpers/lite-harness";
import { tap, typeInto, waitForText, screenText, pickPlace } from "../helpers/flutter-semantics";
import { recordWording } from "../helpers/lite-wording";
import { OTP_CODE } from "../helpers/lite-fake-api";

/**
 * Journey 1: registration without Fayda, for each role
 * (lite-mode.md section 1). Role, (buyer type and company name), name, phone,
 * woreda, password, then the SMS code screen. No Fayda step, no licence scan
 * for the trucker, no Fayda note on the code screen.
 */
const people = [
  { role: "Farmer", name: "Lemma Hailu", phone: "0911000101", woreda: "Bishoftu", steps: 2 },
  { role: "Trucker", name: "Kebede Alemu", phone: "0911000102", woreda: "Adama", steps: 2 },
  { role: "Buyer", name: "Sara Tadesse", phone: "0911000103", woreda: "Adama", steps: 3, company: "Sara Grain Trading" },
] as const;

for (const p of people) {
  test(`J1 registration without Fayda: ${p.role}`, async ({ fake, openAs }) => {
    const page = await openAs(null, { viewport: TALL });
    const slug = p.role.toLowerCase();

    await tap(page, /Register/, { role: "button" });
    await waitForText(page, "Select Role");
    await recordWording(page, `register role (${slug})`);
    await tap(page, new RegExp(`^${p.role}\\n`), { role: "button" });
    await waitForText(page, `Step 1 of ${p.steps}`);
    await shot(page, `j01-${slug}-1-role`);
    await tap(page, /^Continue$/, { role: "button" });

    if (p.role === "Buyer") {
      await waitForText(page, "Buyer Type");
      await tap(page, /^Company/, { role: "button" });
      await typeInto(page, /Company Name/, p.company);
      await recordWording(page, "register buyer type");
      await shot(page, `j01-${slug}-2-company`);
      await tap(page, /^Continue$/, { role: "button" });
    }

    await waitForText(page, "Personal Info");
    const info = await screenText(page);
    // No Fayda step and no licence scan anywhere on the way.
    expect(info).not.toMatch(/fayda|licen[cs]e|national id/i);
    await recordWording(page, `register personal info (${slug})`);

    await typeInto(page, /Display Name/, p.name);
    await typeInto(page, /Phone Number/, p.phone);
    await pickPlace(page, /Search woreda or town|Wereda/, p.woreda);
    await typeInto(page, /^Password/, "TestPass1dev");
    await typeInto(page, /Confirm Password/, "TestPass1dev");
    await shot(page, `j01-${slug}-3-personal`);
    await tap(page, /^Register$/, { role: "button" });

    // The SMS code screen.
    const otp = await waitForText(page, "Confirm your phone");
    expect(otp).toContain("We sent a 6-digit code by SMS");
    expect(otp).not.toMatch(/fayda/i);
    await recordWording(page, `register sms code (${slug})`);
    await shot(page, `j01-${slug}-4-sms-code`);

    // What the app sent: no Fayda token, no licence, the role and the name.
    const register = fake.calls("POST", "/auth/register")[0];
    expect(register, "POST /auth/register was sent").toBeTruthy();
    const body = register.body as Record<string, unknown>;
    expect(register.status).toBe(202);
    expect(body.role).toBe(slug);
    expect(body.displayName).toBe(p.name);
    expect(body.phoneNumber).toBe("+251" + p.phone.slice(1));
    expect(Object.keys(body).filter((k) => /fayda|licen[cs]e/i.test(k))).toEqual([]);
    if (p.role === "Buyer") expect(body.companyName).toBe(p.company);

    // The code signs the new user in.
    // BUG-L01: with semantics on (the tree a screen reader uses) the code
    // field drops focus after the 4th digit, so the last two keys are lost
    // until the field is clicked again. Typed here the way that works.
    await tap(page, /Enter Verification Code/, { role: "textbox" });
    await page.keyboard.type(OTP_CODE.slice(0, 4), { delay: 80 });
    await page.waitForTimeout(400);
    const focusKept = await page.evaluate(
      () => document.activeElement?.getAttribute("aria-label") === "Enter Verification Code",
    );
    test.info().annotations.push({
      type: focusKept ? "note" : "bug",
      description: focusKept
        ? "SMS code field kept focus after 4 digits"
        : "BUG-L01 SMS code field lost focus after the 4th digit (semantics on)",
    });
    console.log(`BUG-L01 ${slug}: focus kept after 4 digits = ${focusKept}`);
    if (!focusKept) await tap(page, /Enter Verification Code/, { role: "textbox" });
    await page.keyboard.type(OTP_CODE.slice(4), { delay: 80 });
    // All six digits in: the screen submits by itself.
    await page.waitForURL((url) => !/login|register/.test(url.pathname), { timeout: 30_000 });
    expect(fake.calls("POST", "/auth/verify-otp")[0]?.status).toBe(200);
    expect(fake.calls("POST", "/auth/fayda").length + fake.calls("POST", "/user/fayda").length).toBe(0);
    await page.waitForTimeout(2500);
    await recordWording(page, `home after registration (${slug})`);
    await shot(page, `j01-${slug}-5-signed-in`);
  });
}
