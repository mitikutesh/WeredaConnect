import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";

import type { Locale } from "@/lib/i18n";

import { TransactionDetailPage } from "./TransactionDetailPage";

/* FUP-35: the transaction timeline names every audit action in words. The escrow-audit
 * refusal rows (ESC-07) used to show their raw snake_case action. */

const mocks = vi.hoisted(() => ({
  detail: { data: undefined as unknown, isLoading: false },
  locale: "en" as Locale,
  ledger: {
    data: undefined as unknown,
    isLoading: false,
    isError: false,
    hasNextPage: false,
    isFetchingNextPage: false,
    fetchNextPage: vi.fn(),
  },
  ledgerCalls: [] as { escrowId: string; enabled: boolean }[],
  extendMutate: vi.fn(),
}));

vi.mock("@/hooks/useQuery", () => ({
  useTransactionDetail: () => mocks.detail,
  useEscrowLedger: (escrowId: string, enabled: boolean) => {
    mocks.ledgerCalls.push({ escrowId, enabled });
    return mocks.ledger;
  },
  useCancelDelivery: () => ({ mutate: vi.fn(), isPending: false }),
  useReopenPickup: () => ({ mutate: vi.fn(), isPending: false }),
  useChangeCommission: () => ({ mutate: vi.fn(), isPending: false }),
  useExtendDropoff: () => ({ mutate: mocks.extendMutate, isPending: false }),
}));

vi.mock("@/hooks/useLocale", async () => {
  const { t } = await import("@/lib/i18n");
  return {
    useLocale: () => ({
      locale: mocks.locale,
      setLocale: vi.fn(),
      t: (key: string) => t(key, mocks.locale),
    }),
  };
});

function detailWithTimeline(timeline: Record<string, unknown>[]) {
  return {
    order: { orderId: "ord-1", status: "in_transit", buyerId: "buyer-1", farmerId: "farmer-1" },
    escrow: null,
    delivery: null,
    timeline,
  };
}

const refusalRow = {
  timestamp: "2026-10-20T08:00:00Z",
  entity: "escrow",
  action: "dispute_refused_not_held",
  fromState: "initiated",
  toState: "initiated",
  actor: "buyer-1",
  detail: "deliveryId=del-1",
};

function renderPage() {
  return render(
    <MemoryRouter>
      <TransactionDetailPage />
    </MemoryRouter>,
  );
}

describe("TransactionDetailPage timeline labels (FUP-35)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  it("labels a dispute refusal row instead of showing the raw action", () => {
    mocks.detail.data = detailWithTimeline([
      refusalRow,
      { ...refusalRow, action: "dispute_refused_other_delivery", detail: "deliveryId=del-2" },
    ]);

    renderPage();

    expect(screen.getByText("Dispute refused (money not held)")).toBeTruthy();
    expect(screen.getByText("Dispute refused (another delivery)")).toBeTruthy();
    expect(screen.queryByText("dispute_refused_not_held")).toBeNull();
    expect(screen.queryByText("dispute_refused_other_delivery")).toBeNull();
  });

  it("uses the admin's language", () => {
    mocks.locale = "am";
    mocks.detail.data = detailWithTimeline([refusalRow]);

    renderPage();

    expect(screen.getByText("ክርክሩ ውድቅ ሆኗል (ገንዘቡ አልተያዘም)")).toBeTruthy();
  });

  it("reads an action it has no label for as words", () => {
    mocks.detail.data = detailWithTimeline([{ ...refusalRow, action: "some_future_action" }]);

    renderPage();

    expect(screen.getByText("Some future action")).toBeTruthy();
    expect(screen.queryByText("some_future_action")).toBeNull();
  });

  /* FUP-80: the from and to states read as each leg's status labels. */
  it("labels the from and to states of each leg", () => {
    mocks.detail.data = detailWithTimeline([
      { ...refusalRow, action: "hold_success", fromState: "initiated", toState: "escrowed" },
      { ...refusalRow, entity: "order", action: "payment_verified", fromState: "payment_submitted", toState: "funded" },
      { ...refusalRow, entity: "delivery", action: "picked_up", fromState: "pending", toState: "pickedUp" },
    ]);

    renderPage();

    expect(screen.getByText(/Initiated\s*Held in escrow/)).toBeTruthy();
    expect(screen.getByText(/Payment submitted\s*Paid/)).toBeTruthy();
    expect(screen.getByText(/Pending\s*Picked up/)).toBeTruthy();
    expect(screen.queryByText(/escrowed|payment_submitted|pickedUp/)).toBeNull();
  });
});

function detailWithEscrow(escrow: Record<string, unknown>) {
  return {
    order: {
      orderId: "ord-1",
      status: "in_transit",
      buyerId: "buyer-1",
      farmerId: "farmer-1",
      paymentMethod: "telebirr",
    },
    escrow,
    delivery: null,
    timeline: [],
  };
}

/* FUP-112: the escrow block shows the expected payout date (releaseNotBefore) when the
 * server returns one, and omits the row when it does not. */
describe("TransactionDetailPage escrow payout date (FUP-112)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  it("shows the expected payout date when releaseNotBefore is set", () => {
    mocks.detail.data = detailWithEscrow({
      status: "escrowed",
      amount: 1000,
      commission: 50,
      farmerPayout: 950,
      releaseNotBefore: "2026-10-26T09:00:00Z",
    });

    renderPage();

    expect(screen.getByText("Expected payout")).toBeTruthy();
  });

  it("hides the expected payout row when releaseNotBefore is absent", () => {
    mocks.detail.data = detailWithEscrow({
      status: "escrowed",
      amount: 1000,
      commission: 50,
      farmerPayout: 950,
    });

    renderPage();

    expect(screen.queryByText("Expected payout")).toBeNull();
  });
});

/* ACC-05: an order whose buyer was deleted. ACC-02 wrote the "Deleted user" sentinel onto the
 * order's buyerName and stripped the buyer's phone from the delivery, so the admin shows the
 * anonymized name and simply omits the missing phone, without a runtime error. */
function detailWithDeletedBuyer() {
  return {
    order: {
      orderId: "ord-1",
      status: "in_transit",
      buyerName: "Deleted user",
      buyerId: "buyer-1",
      farmerName: "Abebe Kebede",
      farmerId: "farmer-1",
    },
    escrow: null,
    delivery: { farmerPhone: "+251900100001" },
    timeline: [],
  };
}

describe("TransactionDetailPage deleted buyer (ACC-05)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  it("shows the buyer as 'Deleted user' and omits the missing phone", () => {
    mocks.detail.data = detailWithDeletedBuyer();

    expect(() => renderPage()).not.toThrow();

    expect(screen.getByText("Deleted user")).toBeTruthy();
    expect(screen.getByText("Abebe Kebede")).toBeTruthy();
    // The buyer phone row is hidden because the delivery no longer carries it.
    expect(screen.queryByText("Buyer phone")).toBeNull();
  });

  it("localizes the deleted-buyer label for the admin's language", () => {
    mocks.locale = "am";
    mocks.detail.data = detailWithDeletedBuyer();

    renderPage();

    expect(screen.getByText("የተሰረዘ ተጠቃሚ")).toBeTruthy();
  });
});

/* FRD-12: the delivery card shows the handoff photos (presigned GETs the server signs for the
 * admin view) as thumbnails that open full size; a leg without a photo shows no row. */
describe("TransactionDetailPage handoff photos (FRD-12)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  function detailWithPhotos(delivery: Record<string, unknown>) {
    return {
      order: { orderId: "ord-1", status: "disputed", buyerId: "buyer-1", farmerId: "farmer-1" },
      escrow: null,
      delivery: { deliveryId: "del-1", status: "disputed", ...delivery },
      timeline: [],
    };
  }

  it("shows each photo as a thumbnail that opens it full size", () => {
    mocks.detail.data = detailWithPhotos({
      pickupPhotoUrl: "https://uploads.s3.test/pickup?sig=1",
      dropoffPhotoUrl: "https://uploads.s3.test/dropoff?sig=2",
    });

    renderPage();

    const pickup = screen.getByRole("img", { name: "Pickup photo" });
    expect(pickup.getAttribute("src")).toBe("https://uploads.s3.test/pickup?sig=1");
    const open = screen.getByRole("link", { name: "Open the Drop-off photo full size" });
    expect(open.getAttribute("href")).toBe("https://uploads.s3.test/dropoff?sig=2");
    expect(open.getAttribute("rel")).toContain("noopener");
  });

  it("shows no photo row for a leg without one", () => {
    mocks.detail.data = detailWithPhotos({ pickupPhotoUrl: "https://uploads.s3.test/pickup?sig=1" });

    renderPage();

    expect(screen.getByRole("img", { name: "Pickup photo" })).toBeTruthy();
    expect(screen.queryByText("Drop-off photo")).toBeNull();
  });

  it("names the photos in the admin's language", () => {
    mocks.locale = "om";
    mocks.detail.data = detailWithPhotos({ dropoffPhotoUrl: "https://uploads.s3.test/dropoff?sig=2" });

    renderPage();

    expect(screen.getByRole("img", { name: "Suuraa geejjibaa" })).toBeTruthy();
  });
});

/* FUP-19: the delivery card offers the cancel of a delivery picked up and never delivered once its money is decided. */
describe("TransactionDetailPage delivery cancel (FUP-19)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  function detail(deliveryStatus: string, escrowStatus: string | null) {
    return {
      order: { orderId: "ord-1", status: "in_transit", buyerId: "buyer-1", farmerId: "farmer-1" },
      escrow: escrowStatus ? { escrowId: "escrow-order-ord-1", status: escrowStatus, amount: 1000 } : null,
      delivery: { deliveryId: "del-1", status: deliveryStatus, version: 3 },
      timeline: [],
    };
  }

  it("offers the cancel on a delivery on the road whose payment was refunded", () => {
    mocks.detail.data = detail("inTransit", "refunded");

    renderPage();

    expect(screen.getByRole("button", { name: "Cancel delivery" })).toBeTruthy();
  });

  it("says to decide the money first while the payment is held", () => {
    mocks.detail.data = detail("pickedUp", "escrowed");

    renderPage();

    expect(screen.queryByRole("button", { name: "Cancel delivery" })).toBeNull();
    expect(screen.getByText(/The payment is still held/)).toBeTruthy();
  });

  it("offers nothing once the delivery is cancelled", () => {
    mocks.detail.data = detail("cancelled", "refunded");

    renderPage();

    expect(screen.queryByRole("button", { name: "Cancel delivery" })).toBeNull();
  });
});

/* ESC-24: the transaction page shows the transport leg and the ledger of the order's escrow. */
describe("TransactionDetailPage legs and ledger (ESC-24)", () => {
  beforeEach(() => {
    mocks.locale = "en";
    mocks.ledger.data = undefined;
    mocks.ledgerCalls.length = 0;
  });

  function detail(escrow: Record<string, unknown> | null) {
    return {
      order: { orderId: "ord-1", status: "disbursing", buyerId: "buyer-1", farmerId: "farmer-1", truckerId: "trucker-1" },
      escrow,
      delivery: null,
      timeline: [],
    };
  }

  it("shows the trucker payout, the leg state and the ledger of a ledger escrow", () => {
    mocks.detail.data = detail({
      escrowId: "escrow-order-ord-1", status: "released", amount: 17250, farmerPayout: 15000, truckerPayout: 1500, commission: 750,
      legStatus: { crop: "released", transport: "held", commission: "kept" }, releasedTotal: 15000, refundedTotal: 0,
      truckerLeg: { state: "held", pending: false, inManualQueue: false },
    });
    mocks.ledger.data = {
      pages: [{ escrowId: "escrow-order-ord-1", settlementModel: "ledger", rows: [
        { ref: "release#farmer", kind: "release", legs: ["crop"], payeeRole: "farmer", payeeId: "farmer-1", amount: 15000,
          status: "sent", gatewayRef: "WCLAAA", attempts: 1, reason: "auto_release", actor: "system",
          createdAt: "2026-11-05T10:00:00Z", updatedAt: "2026-11-05T10:01:00Z" },
      ] }],
    };

    renderPage();

    expect(screen.getByText("Trucker payout").nextElementSibling?.textContent).toBe("1,500.00 Birr");
    expect(screen.getByText("Transport leg")).toBeTruthy();
    expect(screen.getByRole("table", { name: "Ledger" })).toBeTruthy();
    expect(screen.getByText("Sent to gateway")).toBeTruthy();
    expect(mocks.ledgerCalls[0]).toEqual({ escrowId: "escrow-order-ord-1", enabled: true });
  });

  it("keeps the legacy fields for an escrow without a ledger, and shows no ledger without an escrow", () => {
    mocks.detail.data = detail({ escrowId: "escrow-old", status: "escrowed", amount: 1000, farmerPayout: 950, commission: 50 });
    const first = renderPage();
    expect(screen.getByText("Farmer payout")).toBeTruthy();
    expect(screen.queryByRole("heading", { name: "Ledger" })).toBeNull();
    expect(mocks.ledgerCalls.every((call) => !call.enabled)).toBe(true);
    first.unmount();

    mocks.ledgerCalls.length = 0;
    mocks.detail.data = detail(null);
    renderPage();
    expect(mocks.ledgerCalls).toEqual([]);
  });
});

/* FUP-287: the pickup judgement as evidence (the check-ins with what the parties' view leaves out) and the
 * re-open action, in the admin's language. */
describe("TransactionDetailPage pickup judgement (FUP-287)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  function detail(evidence: Record<string, unknown> | undefined, status = "accepted") {
    return {
      order: { orderId: "ord-9", status, version: 7, buyerId: "buyer-9", farmerId: "farmer-9", truckerId: "trucker-9" },
      escrow: null,
      delivery: null,
      timeline: [],
      ...(evidence ? { pickupEvidence: evidence } : {}),
    };
  }

  const judged = {
    judgement: "unchecked_check_in",
    judgedAt: "2026-11-22T06:01:00Z",
    deadlineAt: "2026-11-22T06:00:00Z",
    selfPickup: false,
    pointLatitude: 8.7523,
    pointLongitude: 38.9785,
    checkIns: {
      arrived_pickup: {
        receivedAt: "2026-11-21T07:00:00Z",
        capturedAt: "2026-11-21T06:59:00Z",
        by: "trucker-9",
        latitude: 8.7601,
        longitude: 38.9785,
        accuracyM: 35,
        distanceKm: 0.87,
        distanceChecked: true,
        late: false,
        outOfRange: false,
      },
      crops_ready: {
        receivedAt: "2026-11-22T07:00:00Z",
        by: "farmer-9",
        latitude: 9.1,
        longitude: 38.7,
        distanceKm: 41.2,
        distanceChecked: false,
        late: true,
        outOfRange: true,
      },
    },
    reopenExits: ["pending", "handoff_confirmed"],
  };

  it("shows each check-in's times, fix, distance, measurement and lateness, and the re-open action", () => {
    mocks.detail.data = detail(judged);

    renderPage();

    expect(screen.getByRole("heading", { name: "Pickup judgement" })).toBeTruthy();
    expect(screen.getByText("The arrival could not be measured")).toBeTruthy();
    expect(screen.getByText("Farm point").nextElementSibling?.textContent).toBe("8.75230, 38.97850");
    const arrival = screen.getByRole("region", { name: "Arrival at the farm (trucker)" });
    expect(arrival.textContent).toContain("8.76010, 38.97850 ±35 m");
    expect(arrival.textContent).toContain("0.87 km");
    expect(arrival.textContent).toContain("Measured within 5 km");
    expect(arrival.textContent).toContain("trucker-9");
    const ready = screen.getByRole("region", { name: "Crops are ready (farmer)" });
    expect(ready.textContent).toContain("41.20 km");
    expect(ready.textContent).toContain("Not measured");
    expect(ready.textContent).toContain("Late: received after the deadline, kept as evidence, not counted");
    expect(ready.textContent).toContain("More than 5 km away");
    expect(screen.getByRole("button", { name: "Re-open the pickup" })).toBeTruthy();
  });

  it("says when nobody checked in, names the buyer's arrival on a self-pickup, and explains a no-show", () => {
    mocks.detail.data = detail(
      { judgement: "buyer_no_show", selfPickup: true, deadlineAt: "2026-11-22T06:00:00Z", reopenExits: [] },
      "cancelled",
    );

    renderPage();

    expect(screen.getByRole("region", { name: "Arrival at the farm (buyer)" }).textContent).toContain("No check-in");
    expect(screen.getByText("The buyer did not come to collect")).toBeTruthy();
    expect(screen.getByText(/cannot be re-opened here/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Re-open the pickup" })).toBeNull();
  });

  it("names the last re-open", () => {
    mocks.detail.data = detail({
      judgement: "pending",
      deadlineAt: "2026-11-24T08:00:00Z",
      selfPickup: false,
      reopenExits: [],
      lastReopen: { at: "2026-11-23T08:00:00Z", exit: "pending", fromJudgement: "both_present_no_scan" },
    });

    renderPage();

    expect(screen.getByText("Re-opened").nextElementSibling?.textContent).toContain("Back to pending with a new deadline");
    expect(screen.getByText("Waiting for the pickup deadline")).toBeTruthy();
  });

  it("shows no pickup card for an order never judged by check-ins", () => {
    mocks.detail.data = detail(undefined);

    renderPage();

    expect(screen.queryByRole("heading", { name: "Pickup judgement" })).toBeNull();
    expect(screen.queryByRole("heading", { name: "Drop-off check-in" })).toBeNull();
  });

  /* FUP-604: a check-in whose fix the phone flagged as a mock location says why it was not measured. */
  it("says an arrival was not measured because its fix was mocked, and nothing for an honest one", () => {
    mocks.detail.data = detail({
      ...judged,
      checkIns: {
        arrived_pickup: { ...judged.checkIns.arrived_pickup, distanceChecked: false, mocked: true },
        crops_ready: { ...judged.checkIns.crops_ready, mocked: false },
      },
    });

    renderPage();

    const arrival = screen.getByRole("region", { name: "Arrival at the farm (trucker)" });
    expect(arrival.textContent).toContain("Not measured");
    expect(arrival.textContent).toContain("The phone flagged this fix as a mock location: kept, counted as not measured");
    expect(screen.getByRole("region", { name: "Crops are ready (farmer)" }).textContent).not.toContain("mock location");
  });

  /* FUP-445: a check-in whose fix was coarser than 1,000 m says why it was not measured, on both cards. */
  it("says a check-in was not measured because its fix was coarse, and nothing for a precise one", () => {
    mocks.detail.data = {
      ...detail({
        ...judged,
        checkIns: {
          arrived_pickup: { ...judged.checkIns.arrived_pickup, accuracyM: 3200, distanceChecked: false, coarse: true },
          crops_ready: { ...judged.checkIns.crops_ready, coarse: false },
        },
      }),
      dropoffEvidence: {
        checkIn: { receivedAt: "2026-11-24T10:00:00Z", accuracyM: 2500, distanceChecked: false, late: false, outOfRange: false, coarse: true },
      },
    };

    renderPage();

    const coarse = "The fix was coarser than 1,000 m: kept, counted as not measured";
    const arrival = screen.getByRole("region", { name: "Arrival at the farm (trucker)" });
    expect(arrival.textContent).toContain("Not measured");
    expect(arrival.textContent).toContain(coarse);
    expect(arrival.textContent).not.toContain("mock location");
    expect(screen.getByRole("region", { name: "Crops are ready (farmer)" }).textContent).not.toContain(coarse);
    expect(screen.getByRole("region", { name: "Arrival at the drop-off (trucker)" }).textContent).toContain(coarse);
  });

  it("shows the trucker's drop-off check-in with its mocked fix, and says when there is none yet", () => {
    mocks.detail.data = {
      ...detail(undefined, "in_transit"),
      dropoffEvidence: {
        attempt: {
          receivedAt: "2026-11-24T09:00:00Z",
          by: "trucker-9",
          latitude: 9.0101,
          longitude: 38.7612,
          distanceKm: 12.4,
          distanceChecked: false,
          late: false,
          outOfRange: true,
          mocked: true,
        },
      },
    };

    renderPage();

    expect(screen.getByRole("heading", { name: "Drop-off check-in" })).toBeTruthy();
    expect(screen.getByRole("region", { name: "Arrival at the drop-off (trucker)" }).textContent).toContain("No check-in");
    const attempt = screen.getByRole("region", { name: "Attempt more than 5 km from every drop-off point (trucker)" });
    expect(attempt.textContent).toContain("Distance to the nearest drop-off point");
    expect(attempt.textContent).toContain("12.40 km");
    expect(attempt.textContent).toContain("More than 5 km from every drop-off point: kept as evidence, never counted as a check-in");
    expect(attempt.textContent).toContain("mock location");
  });

  /* A T8 delivery_overdue order: the drop-off judgement covers it and nothing is stored, so the server sends {}. */
  it("says No check-in for an order the drop-off judgement covers with nothing stored", () => {
    mocks.detail.data = { ...detail(undefined, "disputed"), dropoffEvidence: {} };

    renderPage();

    expect(screen.getByRole("heading", { name: "Drop-off check-in" })).toBeTruthy();
    expect(screen.getByRole("region", { name: "Arrival at the drop-off (trucker)" }).textContent).toContain("No check-in");
    expect(screen.queryByRole("region", { name: "Attempt more than 5 km from every drop-off point (trucker)" })).toBeNull();
  });

  it.each([
    ["am", "ማውረጃው ላይ የመገኘት ማረጋገጫ", "ማውረጃው ላይ መድረስ (አሽከርካሪ)"],
    ["om", "Mirkaneessa argamuu bakka buufannaa", "Bakka buufannaa ga'uu (konkolaachisaa)"],
  ] as const)("renders the drop-off check-in in %s", (locale, heading, region) => {
    mocks.locale = locale;
    mocks.detail.data = {
      ...detail(undefined, "in_transit"),
      dropoffEvidence: {
        checkIn: { receivedAt: "2026-11-24T10:00:00Z", distanceChecked: false, late: false, outOfRange: false, mocked: true },
      },
    };

    renderPage();

    expect(screen.getByRole("heading", { name: heading })).toBeTruthy();
    expect(screen.getByRole("region", { name: region }).textContent).not.toContain("mock location");
  });

  it.each([
    ["am", "የመረከብ ውሳኔ", "መድረሱ ሊለካ አልቻለም", "እርሻው ላይ መድረስ (አሽከርካሪ)", "መረከቡን እንደገና ክፈት"],
    ["om", "Murtii fudhannaa", "Dhufiinsi safaramuu hin dandeenye", "Qonna irra ga'uu (konkolaachisaa)", "Fudhannaa irra deebi'ii bani"],
  ] as const)("renders in %s", (locale, heading, judgement, arrival, action) => {
    mocks.locale = locale;
    mocks.detail.data = detail(judged);

    renderPage();

    expect(screen.getByRole("heading", { name: heading })).toBeTruthy();
    expect(screen.getByText(judgement)).toBeTruthy();
    expect(screen.getByRole("region", { name: arrival })).toBeTruthy();
    expect(screen.getByRole("button", { name: action })).toBeTruthy();
  });

  /* FUP-330: a judged trucker no-show offers its own re-open next to the judgement's, while the server names exits. */
  const truckerNoShow = {
    judgement: "trucker_no_show",
    judgedAt: "2026-11-22T06:01:00Z",
    deadlineAt: "2026-11-22T06:00:00Z",
    selfPickup: false,
    reopenExits: [],
    noShowReopenExits: ["pending", "handoff_confirmed"],
  };

  it("offers the no-show re-open for a trucker no-show the buyer has not chosen on", () => {
    mocks.detail.data = detail(truckerNoShow, "awaiting_transport");

    renderPage();

    expect(screen.getByText("The trucker did not show up")).toBeTruthy();
    expect(screen.getByText(/re-open the no-show below while the buyer has not chosen/)).toBeTruthy();
    expect(screen.getByRole("button", { name: "Re-open the no-show" })).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Re-open the pickup" })).toBeNull();
  });

  it("offers nothing and explains, once the buyer chose", () => {
    mocks.detail.data = detail({ ...truckerNoShow, noShowReopenExits: [] }, "cancelled");

    renderPage();

    expect(screen.getByText(/cannot be re-opened here/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Re-open the no-show" })).toBeNull();
  });

  it.each([
    ["am", "ያለመገኘቱን እንደገና ክፈት"],
    ["om", "Dhabamuu irra deebi'ii bani"],
  ] as const)("names the no-show re-open in %s", (locale, action) => {
    mocks.locale = locale;
    mocks.detail.data = detail(truckerNoShow, "awaiting_transport");

    renderPage();

    expect(screen.getByRole("button", { name: action })).toBeTruthy();
  });

  /* FUP-339: an order on the road whose T8 can still be extended shows its deadline and offers the extension once. */
  it("shows the drop-off deadline and offers the extension while the server says it is extendable", () => {
    mocks.extendMutate.mockReset();
    mocks.detail.data = {
      ...detail(undefined, "in_transit"),
      dropoffEvidence: { deadlineAt: "2026-12-09T04:00:00Z", extendable: true, extensionMaxHours: 48 },
    };

    renderPage();

    expect(screen.getByText("Drop-off deadline")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Extend the drop-off deadline" })).toBeTruthy();
  });

  it("shows the one extension made, and offers no other", () => {
    mocks.detail.data = {
      ...detail(undefined, "in_transit"),
      dropoffEvidence: {
        deadlineAt: "2026-12-10T04:00:00Z",
        extension: {
          at: "2026-12-08T08:00:00Z",
          hours: 24,
          fromDeadlineAt: "2026-12-09T04:00:00Z",
          toDeadlineAt: "2026-12-10T04:00:00Z",
        },
      },
    };

    renderPage();

    expect(screen.getByText("Deadline extended")).toBeTruthy();
    expect(screen.getByText(/by 24 hours, from/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Extend the drop-off deadline" })).toBeNull();
  });

  it("sends the extension with the order id and the version the page read", async () => {
    mocks.extendMutate.mockReset();
    mocks.detail.data = {
      ...detail(undefined, "in_transit"),
      dropoffEvidence: { deadlineAt: "2026-12-09T04:00:00Z", extendable: true, extensionMaxHours: 48 },
    };
    const user = userEvent.setup();

    renderPage();
    await user.click(screen.getByRole("button", { name: "Extend the drop-off deadline" }));
    await user.type(screen.getByLabelText("What the trucker reported"), "Axle broke near Woliso, mechanic on the way.");
    await user.click(screen.getByRole("button", { name: "Review" }));
    await user.click(screen.getByRole("button", { name: "Yes, extend" }));

    expect(mocks.extendMutate).toHaveBeenCalledWith(
      { orderId: "ord-9", reason: "Axle broke near Woliso, mechanic on the way.", expectedVersion: 7, hours: 24 },
      expect.anything(),
    );
  });
});

/* The negotiated commission (order-lifecycle.md 2.26.0): the payment card of an order with no payment yet shows its
 * rate and commission, and offers the change only while the order is unpaid (created or pending_payment). */
describe("TransactionDetailPage commission change", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  function detail(status: string, escrow: Record<string, unknown> | null = null) {
    return {
      order: {
        orderId: "ord-7",
        status,
        version: 4,
        buyerId: "buyer-7",
        farmerId: "farmer-7",
        cropCost: 1000,
        transportCost: 200,
        commissionRate: 0.025,
        commissionAmount: 25,
        orderTotal: 1225,
      },
      escrow,
      delivery: null,
      timeline: [],
    };
  }

  it.each(["created", "pending_payment"])("shows the rate and commission and offers the change on a %s order", (status) => {
    mocks.detail.data = detail(status);

    renderPage();

    expect(screen.getByText("Commission rate").nextElementSibling?.textContent).toBe("2.5%");
    expect(screen.getByText("Commission").nextElementSibling?.textContent).toBe("25.00 Birr");
    expect(screen.getByText("Order total").nextElementSibling?.textContent).toBe("1,225.00 Birr");
    expect(screen.getByRole("button", { name: "Change commission" })).toBeTruthy();
  });

  it.each(["payment_submitted", "funded", "accepted", "cancelled"])("offers no change once the order is %s", (status) => {
    mocks.detail.data = detail(status);

    renderPage();

    expect(screen.getByText("Commission rate").nextElementSibling?.textContent).toBe("2.5%");
    expect(screen.queryByRole("button", { name: "Change commission" })).toBeNull();
  });

  // Order-lifecycle 2.36.0: the buyer's cancel fee and who gets which part of it.
  it("shows the cancel fee and its parts, only on an order that has one", () => {
    const data = detail("cancelled");
    mocks.detail.data = {
      ...data,
      order: { ...data.order, cancelFeeTotal: 1, cancelFeeFarmer: 0.85, cancelFeeTrucker: 0.1, cancelFeePlatform: 0.05 },
    };
    const { unmount } = renderPage();
    expect(screen.getByText("Cancel fee").nextElementSibling?.textContent).toBe(
      "1.00 Birr (farmer 0.85 Birr, trucker 0.10 Birr, WeredaConnect 0.05 Birr)",
    );
    unmount();

    mocks.detail.data = data;
    renderPage();
    expect(screen.queryByText("Cancel fee")).toBeNull();
  });

  it("offers no change when the order has an escrow", () => {
    mocks.detail.data = detail("pending_payment", { escrowId: "escrow-order-ord-7", status: "initiated", amount: 1225 });

    renderPage();

    expect(screen.queryByRole("button", { name: "Change commission" })).toBeNull();
  });

  it("hides the rate row of an order that carries no rate", () => {
    const data = detail("created");
    mocks.detail.data = { ...data, order: { ...data.order, commissionRate: undefined } };

    renderPage();

    expect(screen.queryByText("Commission rate")).toBeNull();
    expect(screen.getByRole("button", { name: "Change commission" })).toBeTruthy();
  });

  it.each([
    ["am", "የኮሚሽን መጠን", "ኮሚሽኑን ቀይር"],
    ["om", "Dhibbantaa komishinii", "Komishinii jijjiiri"],
  ] as const)("names the rate and the change in %s", (locale, rateLabel, action) => {
    mocks.locale = locale;
    mocks.detail.data = detail("created");

    renderPage();

    expect(screen.getByText(rateLabel)).toBeTruthy();
    expect(screen.getByRole("button", { name: action })).toBeTruthy();
  });
});

/* GCR-07 (reputation-api.md 1.8): each party's conduct stamp, so an admin can see why the order scored as it did. */
describe("TransactionDetailPage conduct stamp (GCR-07)", () => {
  beforeEach(() => {
    mocks.locale = "en";
  });

  function detail(conduct: Record<string, unknown> | undefined) {
    return {
      order: { orderId: "ord-5", status: "settled", buyerId: "buyer-5", farmerId: "farmer-5", truckerId: "trucker-5" },
      escrow: null,
      delivery: null,
      timeline: [],
      ...(conduct ? { conduct } : {}),
    };
  }

  const times = { occurredAt: "2026-11-20T10:00:00.000Z", recordedAt: "2026-11-20T10:00:05.000Z" };

  const farmer = {
    party: "farmer",
    userId: "farmer-5",
    offered: 2,
    earned: 2,
    counted: true,
    steps: [
      { id: "as_described", result: "earned" },
      { id: "stock_current", result: "earned" },
    ],
    ...times,
  };

  const trucker = {
    party: "trucker",
    userId: "trucker-5",
    offered: 4,
    earned: 3,
    counted: false,
    notCountedReason: "pair_cap",
    steps: [
      { id: "pickup_scanned", result: "earned" },
      { id: "pickup_fix", result: "left_out", reason: "no_signal" },
      { id: "pickup_photo", result: "missed" },
      { id: "picked_up_on_day", result: "earned" },
      { id: "trip_shared", result: "earned" },
    ],
    ...times,
  };

  const buyer = {
    party: "buyer",
    userId: "buyer-5",
    offered: 3,
    earned: 2,
    counted: true,
    steps: [
      { id: "confirmed_in_person", result: "earned" },
      { id: "dropoff_photo", result: "left_out", reason: "web" },
      { id: "rated_parties", result: "missed" },
      { id: "farm_point_measured", result: "earned" },
    ],
    ...times,
    reevaluatedAt: "2026-11-21T08:00:00.000Z",
  };

  it("shows each party's score, whether it counts, and every step with its result and why it was left out", () => {
    mocks.detail.data = detail({ parties: [farmer, trucker, buyer] });

    renderPage();

    expect(screen.getByRole("heading", { name: "Handoff conduct" })).toBeTruthy();
    expect(screen.queryByRole("alert")).toBeNull();

    const farmerStamp = screen.getByRole("region", { name: "Farmer" });
    expect(farmerStamp.textContent).toContain("2 of 2 steps taken");
    expect(within(farmerStamp).getByText("Verified handoffs").nextElementSibling?.textContent).toBe("Counted");
    expect(within(farmerStamp).getByRole("link", { name: "farmer-5" }).getAttribute("href")).toBe("/users/farmer-5");
    expect(within(farmerStamp).getByText("Settled")).toBeTruthy();
    expect(within(farmerStamp).getByText("Stamped")).toBeTruthy();
    expect(within(farmerStamp).queryByText("Re-evaluated (late rating or photo)")).toBeNull();
    expect(within(farmerStamp).getByText("Goods as described")).toBeTruthy();

    const truckerStamp = screen.getByRole("region", { name: "Trucker" });
    expect(truckerStamp.textContent).toContain("3 of 4 steps taken");
    expect(within(truckerStamp).getByText("Verified handoffs").nextElementSibling?.textContent).toBe(
      "Not countedAlready 2 counted orders with the same party within 30 days",
    );
    const steps = within(truckerStamp).getByRole("table", { name: "Trucker: steps" });
    expect(within(steps).getAllByRole("columnheader").map((h) => h.textContent)).toEqual(["Step", "Result", "Why left out"]);
    const cells = (label: string) =>
      Array.from(within(steps).getByText(label).closest("tr")?.querySelectorAll("td") ?? []).map((td) => td.textContent);
    expect(cells("GPS fix at pickup")).toEqual(["GPS fix at pickup", "Left out", "No GPS signal in time"]);
    expect(cells("Pickup photo")).toEqual(["Pickup photo", "Missed", ""]);
    expect(cells("Pickup QR scanned, not typed")).toEqual(["Pickup QR scanned, not typed", "Earned", ""]);

    const buyerStamp = screen.getByRole("region", { name: "Buyer" });
    expect(buyerStamp.textContent).toContain("2 of 3 steps taken");
    expect(within(buyerStamp).getByText("Re-evaluated (late rating or photo)")).toBeTruthy();
    expect(within(buyerStamp).getByText("The web app cannot take this step")).toBeTruthy();
    // A step the admin has no label for yet reads as its id.
    expect(within(buyerStamp).getByText("farm_point_measured")).toBeTruthy();

    // Farmer, trucker, buyer, in the order the server lists them.
    expect(screen.getAllByRole("region").map((r) => r.getAttribute("aria-label"))).toEqual(["Farmer", "Trucker", "Buyer"]);
  });

  it("says the order is not stamped yet when no party has a stamp", () => {
    mocks.detail.data = detail({ parties: [] });

    renderPage();

    expect(screen.getByText("Not stamped yet: the stamp is written when the order settles.")).toBeTruthy();
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("warns when some stamps could not be read and still lists the ones read", () => {
    mocks.detail.data = detail({ parties: [farmer], readFailed: true });

    renderPage();

    expect(screen.getByRole("alert").textContent).toBe(
      "Some parties' stamps could not be read, so they are missing here. Reload the page to try again.",
    );
    expect(screen.getByRole("region", { name: "Farmer" })).toBeTruthy();
  });

  it("does not call an order unstamped when no stamp could be read", () => {
    mocks.detail.data = detail({ parties: [], readFailed: true });

    renderPage();

    expect(screen.getByRole("alert")).toBeTruthy();
    expect(screen.queryByText(/Not stamped yet/)).toBeNull();
  });

  it("shows no conduct card when the server sends no conduct", () => {
    mocks.detail.data = detail(undefined);

    renderPage();

    expect(screen.queryByRole("heading", { name: "Handoff conduct" })).toBeNull();
  });

  it.each([
    ["am", "የርክክብ ስነ ምግባር", "ገበሬ", "በመውሰጃ የGPS ቦታ", "በጊዜው የGPS ምልክት አልተገኘም"],
    ["om", "Amala walharkaan qaqqabsiisuu", "Qonnaan bulaa", "Bakka GPS fudhannaa irratti", "Mallattoon GPS yeroodhaan hin argamne"],
  ] as const)("uses the admin's language in %s", (locale, title, farmerLabel, step, reason) => {
    mocks.locale = locale;
    mocks.detail.data = detail({ parties: [farmer, trucker] });

    renderPage();

    expect(screen.getByRole("heading", { name: title })).toBeTruthy();
    expect(screen.getByRole("region", { name: farmerLabel })).toBeTruthy();
    expect(screen.getByText(step)).toBeTruthy();
    expect(screen.getByText(reason)).toBeTruthy();
  });
});
