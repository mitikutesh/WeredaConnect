import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { formatDateTime, t as translate, type Locale } from "@/lib/i18n";
import { extensionHours, isValidExtensionReason } from "@/lib/pickup";

import { ExtendDropoff } from "./ExtendDropoff";

/* FUP-339 (spec E7): an admin extends the drop-off deadline T8 once after the trucker reported a breakdown. The
 * mutation hook is mocked; the English strings are real, so the tests also prove the dropoffExtend.* keys exist. */

type MutateOptions = {
  onSuccess?: (result: { alreadyApplied?: boolean; dropoffDeadlineAt?: string }) => void;
  onError?: (err: unknown) => void;
};

const mocks = vi.hoisted(() => ({
  mutate: vi.fn<(vars: unknown, opts?: MutateOptions) => void>(),
}));

vi.mock("@/hooks/useQuery", () => ({
  useExtendDropoff: () => ({ mutate: mocks.mutate, isPending: false }),
}));

vi.mock("@/hooks/useLocale", async () => {
  const { t } = await import("@/lib/i18n");
  return {
    useLocale: () => ({
      locale: "en" as const,
      setLocale: vi.fn(),
      t: (key: string) => t(key, "en"),
    }),
  };
});

const REASON = "Trucker called: the axle broke near Woliso, a mechanic is on the way.";
const NEW_DEADLINE = "2026-12-10T04:00:00.0000000Z";

function renderIt(maxHours = 48) {
  render(<ExtendDropoff orderId="ord-339" version={9} maxHours={maxHours} />);
}

async function fillAndConfirm(user: ReturnType<typeof userEvent.setup>) {
  await user.click(screen.getByRole("button", { name: "Extend the drop-off deadline" }));
  await user.type(screen.getByLabelText("What the trucker reported"), REASON);
  await user.click(screen.getByRole("button", { name: "Review" }));
  await user.click(screen.getByRole("button", { name: "Yes, extend" }));
}

describe("ExtendDropoff (FUP-339)", () => {
  beforeEach(() => {
    mocks.mutate.mockReset();
  });

  it("asks the hours and what the trucker reported, confirms before sending, then sends them with the version", async () => {
    mocks.mutate.mockImplementation((_vars, opts) => opts?.onSuccess?.({ dropoffDeadlineAt: NEW_DEADLINE }));
    const user = userEvent.setup();
    renderIt();

    await user.click(screen.getByRole("button", { name: "Extend the drop-off deadline" }));
    expect(screen.getByText("Extend the drop-off deadline once")).toBeTruthy();
    expect((screen.getByLabelText("Hours added") as HTMLSelectElement).value).toBe("24");
    await user.selectOptions(screen.getByLabelText("Hours added"), "48");
    await user.type(screen.getByLabelText("What the trucker reported"), `  ${REASON}  `);
    await user.click(screen.getByRole("button", { name: "Review" }));

    expect(screen.getByText("Move the drop-off deadline 48 hours later?")).toBeTruthy();
    expect(screen.getByText(`What the trucker reported: ${REASON}`)).toBeTruthy();
    expect(screen.getByText("This can be done only once for this order.")).toBeTruthy();
    expect(screen.getByText(/The buyer can report the goods as not delivered only after the new deadline/)).toBeTruthy();
    expect(mocks.mutate).not.toHaveBeenCalled();

    await user.click(screen.getByRole("button", { name: "Yes, extend" }));

    expect(mocks.mutate).toHaveBeenCalledWith(
      { orderId: "ord-339", reason: REASON, expectedVersion: 9, hours: 48 },
      expect.anything(),
    );
    expect(screen.getByRole("status").textContent).toBe(
      `The drop-off deadline is now ${formatDateTime(NEW_DEADLINE)}.`,
    );
  });

  it("offers only the hours within the server's bound", async () => {
    const user = userEvent.setup();
    renderIt(24);

    await user.click(screen.getByRole("button", { name: "Extend the drop-off deadline" }));
    const options = Array.from((screen.getByLabelText("Hours added") as HTMLSelectElement).options).map((o) => o.value);
    expect(options).toEqual(["12", "24"]);
  });

  it("offers nothing without a bound", () => {
    render(<ExtendDropoff orderId="ord-339" version={9} maxHours={undefined} />);

    expect(screen.queryByRole("button", { name: "Extend the drop-off deadline" })).toBeNull();
  });

  it("needs a reason of 10 to 500 characters before the review", async () => {
    const user = userEvent.setup();
    renderIt();

    await user.click(screen.getByRole("button", { name: "Extend the drop-off deadline" }));
    const review = screen.getByRole("button", { name: "Review" }) as HTMLButtonElement;
    expect(review.disabled).toBe(true);
    await user.type(screen.getByLabelText("What the trucker reported"), "  flat  ");
    expect(review.disabled).toBe(true);
    await user.type(screen.getByLabelText("What the trucker reported"), "tyre on the way");
    expect(review.disabled).toBe(false);
  });

  it("says a replay was already applied", async () => {
    mocks.mutate.mockImplementation((_vars, opts) =>
      opts?.onSuccess?.({ alreadyApplied: true, dropoffDeadlineAt: NEW_DEADLINE }),
    );
    const user = userEvent.setup();
    renderIt();

    await fillAndConfirm(user);

    expect(screen.getByRole("status").textContent).toBe("This extension was already applied.");
  });

  it.each([
    ["DROPOFF_EXTEND_NOT_ALLOWED", "it was extended once already"],
    ["DROPOFF_EXTEND_CHANGED", "The order changed since the page was loaded."],
    ["DROPOFF_EXTEND_INVALID", "the hours within the allowed range"],
    ["SOMETHING_ELSE", "Action failed"],
  ])("shows the refusal %s in words and keeps the form", async (code, words) => {
    mocks.mutate.mockImplementation((_vars, opts) => opts?.onError?.({ code, message: "server text" }));
    const user = userEvent.setup();
    renderIt();

    await fillAndConfirm(user);

    expect(screen.getByRole("alert").textContent).toContain(words);
    expect(screen.getByLabelText("What the trucker reported")).toBeTruthy();
  });

  it.each<Locale>(["en", "am", "om"])("has every string in %s", (locale) => {
    const keys = [
      "action", "title", "hint", "hours", "hoursOption", "reason", "reasonHint", "review", "confirmQuestion", "once",
      "buyerWaits", "confirm", "back", "cancel", "done", "doneShort", "already",
    ].map((k) => `dropoffExtend.${k}`);
    const codes = ["INVALID", "NOT_ALLOWED", "CHANGED"].map((c) => `errors.DROPOFF_EXTEND_${c}`);
    const card = ["dropoff.deadline", "dropoff.extension", "dropoff.extensionValue"];
    for (const key of [...keys, ...codes, ...card, "transactions.action_dropoff_deadline_extended"]) {
      expect(translate(key, locale)).not.toBe(key);
    }
  });
});

describe("the extension helpers (FUP-339)", () => {
  it.each<[number | undefined, number[]]>([
    [48, [12, 24, 48]],
    [24, [12, 24]],
    [6, [6]],
    [0, []],
    [undefined, []],
  ])("offers within a bound of %s hours: %j", (max, offered) => {
    expect(extensionHours(max)).toEqual(offered);
  });

  it("takes a reason of 10 to 500 characters once trimmed", () => {
    expect(isValidExtensionReason("   short   ")).toBe(false);
    expect(isValidExtensionReason("a".repeat(10))).toBe(true);
    expect(isValidExtensionReason("a".repeat(500))).toBe(true);
    expect(isValidExtensionReason("a".repeat(501))).toBe(false);
  });
});
