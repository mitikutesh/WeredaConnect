import { describe, expect, it } from "vitest";

import en from "@/i18n/en.json";
import { t, type Locale } from "@/lib/i18n";
import { NO_FIX_CAUSES } from "@/lib/evidence";
import { NO_SHOW_EVENTS } from "@/lib/pickup";

/* Every key the manual payouts page (ESC-02) reads must exist in all three locales,
 * otherwise the page shows the raw key to an Amharic or Afan Oromo admin. */

const locales: Locale[] = ["en", "am", "om"];

const payoutKeys = Object.keys(en.payouts).map((k) => `payouts.${k}`);
const otherKeys = [
  "nav.manualPayouts",
  "disputes.farmerWins",
  "disputes.buyerWins",
  "errors.ESCROW_015",
  "errors.ESCROW_029",
  "errors.ESCROW_034",
  "errors.ESCROW_035",
  "errors.ESCROW_036",
  "errors.ESCROW_037",
  "errors.ADMIN_013",
];

describe("manual payout strings exist in every locale", () => {
  for (const locale of locales) {
    it(`${locale} has every payouts key, the nav label and the new error codes`, () => {
      const missing = [...payoutKeys, ...otherKeys].filter((key) => t(key, locale) === key);
      expect(missing).toEqual([]);
    });
  }

  it("keeps the placeholders the page fills in", () => {
    for (const locale of locales) {
      expect(t("payouts.age", locale)).toContain("{hours}");
      expect(t("payouts.confirmPaid", locale)).toContain("{amount}");
      expect(t("payouts.confirmPaid", locale)).toContain("{phone}");
      expect(t("payouts.confirmFound", locale)).toContain("{amount}");
      expect(t("payouts.confirmFound", locale)).toContain("{phone}");
      expect(t("payouts.outcomeUnknownHint", locale)).toContain("{gatewayRef}");
      expect(t("payouts.lockAge", locale)).toContain("{hours}");
      expect(t("payouts.verdictConflict", locale)).toContain("{verdict}");
    }
  });
});

/* FUP-02: the unapplied payments page, its error codes and the two timeline rows a recorded
 * refund writes (escrow-audit and transaction-audit). */
describe("unapplied payment strings exist in every locale", () => {
  const unappliedKeys = Object.keys(en.unapplied).map((k) => `unapplied.${k}`);
  const keys = [
    ...unappliedKeys,
    "nav.unappliedPayments",
    "errors.ESCROW_015",
    "errors.ESCROW_036",
    "errors.ESCROW_040",
    "errors.ESCROW_042",
    "errors.ESCROW_043",
    "errors.ESCROW_044",
    // ESC-20: a duplicate payment the escrow ledger refunds is recorded in Manual Payouts, not here.
    "errors.ESCROW_045",
    // ESC-20: a split verdict that does not fit what the escrow holds.
    "errors.ADMIN_021",
    "transactions.action_order_payment_refunded_manual",
    "transactions.action_admin_payment_refunded_manual",
  ];

  for (const locale of locales) {
    it(`${locale} has every unapplied key, the nav label, the error codes and the timeline labels`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }

  it("keeps the placeholders the page fills in", () => {
    for (const locale of locales) {
      expect(t("unapplied.paymentUnknown", locale)).toContain("{merchOrderId}");
      expect(t("unapplied.confirmRefund", locale)).toContain("{amount}");
      expect(t("unapplied.confirmRefund", locale)).toContain("{payment}");
      expect(t("unapplied.confirmRefund", locale)).toContain("{ref}");
      expect(t("unapplied.reason_status", locale)).toContain("{status}");
      expect(t("unapplied.reason_error", locale)).toContain("{code}");
    }
  });
});

/* FRD-03: an escrow held for fraud review, and its audit actions, are labelled in every locale. */
describe("fraud hold labels exist in every locale", () => {
  const keys = [
    "escrows.held",
    "transactions.escrow_held",
    "transactions.action_fraud_hold",
    "transactions.action_fraud_hold_release",
    "transactions.action_fraud_hold_refund",
  ];
  for (const locale of locales) {
    it(`${locale} labels the held status and its actions`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }
});

/* FRD-05: the Fraud Review action results, the decision labels and the codes the actions answer with. */
describe("fraud review strings exist in every locale", () => {
  const keys = [
    ...Object.keys(en.fraud).map((k) => `fraud.${k}`),
    "errors.ADMIN_009",
    "errors.ADMIN_017",
    "users.buyer",
    "users.farmer",
    "users.trucker",
    "escrows.escrowed",
    "escrows.disputed",
    "escrows.dispute_resolved",
    "escrows.held",
    // FRD-07: the held queue's amount column and its queued-payout answer, the dashboard's held
    // count, and the suspend reason on the user page.
    "escrows.amount",
    "errors.ESCROW_034",
    "errors.ESCROW_016",
    "dashboard.fraudFlags",
    "dashboard.heldEscrows",
    "users.suspendReason",
    "users.suspendReason_fraud_confirmed",
  ];
  for (const locale of locales) {
    it(`${locale} has every fraud key and the codes`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }

  it("keeps the placeholders the page fills in", () => {
    for (const locale of locales) {
      expect(t("fraud.result_reject", locale)).toContain("{userId}");
      expect(t("fraud.result_whitelist", locale)).toContain("{date}");
      // FRD-07
      expect(t("fraud.riskScore", locale)).toContain("{score}");
      expect(t("fraud.riskScore", locale)).toContain("{tier}");
      expect(t("fraud.confirm_release", locale)).toContain("{amount}");
      expect(t("fraud.confirm_refund", locale)).toContain("{amount}");
    }
  });

  it("FRD-07: labels every risk tier, hold reason and held-for value the server sends", () => {
    const values = [
      ...["low", "medium", "high", "critical"].map((v) => `fraud.tier_${v}`),
      ...["fraud_confirmed", "account_suspended", "risk_critical"].map((v) => `fraud.holdReason_${v}`),
      ...["release", "refund"].map((v) => `fraud.heldFor_${v}`),
      ...["release", "refund"].map((v) => `fraud.confirm_${v}`),
      ...["release", "refund"].map((v) => `fraud.confirmButton_${v}`),
      ...["release", "refund"].map((v) => `fraud.verdictOnly_${v}`),
      ...["release", "refund"].map((v) => `fraud.settled_${v}`),
    ];
    for (const locale of locales) {
      expect(values.filter((key) => t(key, locale) === key)).toEqual([]);
    }
  });

  it("keeps the fraud wording of ADMIN_006 and ADMIN_007 off the shared error keys", () => {
    // The user page answers its own ADMIN_007 (user not found) through errors.*.
    for (const locale of locales) {
      expect(t("errors.ADMIN_006", locale)).toBe("errors.ADMIN_006");
      expect(t("errors.ADMIN_007", locale)).toBe("errors.ADMIN_007");
    }
  });
});

/* ESC-08: a party's cancel (and the system cancel of a dispute verdict) is audited as
 * delivery_cancelled; without a label the transaction timeline shows the raw key. */
describe("delivery cancel audit label exists in every locale", () => {
  for (const locale of locales) {
    it(`${locale} labels action_delivery_cancelled`, () => {
      const key = "transactions.action_delivery_cancelled";
      expect(t(key, locale)).not.toBe(key);
    });
  }
});

/* FUP-16: the dispute disposition panel, its error codes and the new timeline actions. */
describe("dispute disposition strings exist in every locale", () => {
  const disputeKeys = [
    "tabOpen",
    "tabAwaiting",
    "awaitingHint",
    "chooseDisposition",
    "saved",
    "verdict_farmer_wins",
    "verdict_buyer_wins",
    "dispositionTitle",
    "caseGoodsMoving",
    "caseBeforeDelivery",
    "dispositionLegend",
    "disposition_return_to_farmer",
    "disposition_delivered_anyway",
    "disposition_settle_now",
    "disposition_wait_for_delivery",
    "dispositionHint_return_to_farmer",
    "dispositionHint_delivered_anyway",
    "dispositionHint_settle_now",
    "dispositionHint_wait_for_delivery",
    // FUP-64: the exit of a verdict no goods disposition fits.
    "caseNoFit",
    "disposition_settle_as_is",
    "dispositionHint_settle_as_is",
    "dispositionReason",
    "dispositionReasonHint",
    "confirmDisposition",
    "recordedChoice",
    "noChoice",
    "loadMore",
  ].map((k) => `disputes.${k}`);
  const otherKeys = [
    "errors.ADMIN_015",
    "errors.ADMIN_016",
    "transactions.action_dispute_resolved_goods_returned",
    "transactions.action_dispute_resolved_delivered_anyway",
    "transactions.action_dispute_resolved_settled_early",
    "transactions.action_dispute_resolved_waiting_for_delivery",
    "transactions.action_dispute_resolved_settled_as_is",
    "common.cancel",
  ];
  for (const locale of locales) {
    it(`${locale} has every disposition key`, () => {
      const missing = [...disputeKeys, ...otherKeys].filter((key) => t(key, locale) === key);
      expect(missing).toEqual([]);
    });
  }
});

/* LT-13: the dispute page, its Trip trail tab and the trail's not-found code. */
describe("trip trail strings exist in every locale", () => {
  const keys = [
    ...Object.keys(en.trail).map((k) => `trail.${k}`),
    "disputes.detailTitle",
    "disputes.evidence",
    "disputes.raisedAt",
    "disputes.delivery",
    "errors.ADMIN_018",
    "common.retry",
  ];
  for (const locale of locales) {
    it(`${locale} has every trail key`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }

  it("keeps the placeholders the tab fills in", () => {
    const placeholders: Record<string, string[]> = {
      window: ["{from}", "{until}"],
      windowOpen: ["{from}"],
      mapLabel: ["{fixes}"],
      legValue: ["{km}", "{minutes}", "{kmh}"],
      legSameTime: ["{km}"],
      flagCoarse: ["{meters}"],
      flagLate: ["{time}"],
      event_paused: ["{time}"],
      pauseRange: ["{from}", "{until}"],
      gapRange: ["{from}", "{until}", "{minutes}"],
      saysSharedWholeWay: ["{fixes}"],
      saysGaps: ["{gaps}"],
      saysDeclined: ["{fixes}"],
      saysNoJumps: ["{kmh}"],
      saysJumps: ["{jumps}"],
      saysMocked: ["{count}"],
      saysCoarse: ["{count}"],
      saysLate: ["{count}"],
      saysPauses: ["{count}"],
      saysDistance: ["{km}", "{minutes}"],
    };
    for (const locale of locales) {
      for (const [key, names] of Object.entries(placeholders)) {
        for (const name of names) {
          expect([locale, key, t(`trail.${key}`, locale).includes(name)]).toEqual([locale, key, true]);
        }
      }
    }
  });
});

/* FRD-14: the dispute evidence tabs, their error codes and the audit row of a message read. */
describe("dispute evidence strings exist in every locale", () => {
  const evidenceKeys = Object.keys(en.evidence).map((k) => `evidence.${k}`);
  const keys = [
    ...evidenceKeys,
    "errors.ADMIN_003",
    "errors.ADMIN_004",
    "errors.ADMIN_019",
    "errors.ADMIN_020",
    "transactions.action_admin_dispute_messages_read",
  ];

  for (const locale of locales) {
    it(`${locale} has every evidence key`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }

  it("FUP-440: names every cause of a missing fix and both platforms the server stores", () => {
    const stored = [...NO_FIX_CAUSES.map((c) => `evidence.gpsCause_${c}`), "evidence.platform_android", "evidence.platform_web"];
    for (const locale of locales) {
      expect([locale, stored.filter((key) => t(key, locale) === key)]).toEqual([locale, []]);
    }
  });

  it("keeps the placeholders the tabs fill in", () => {
    const placeholders: Record<string, string[]> = {
      tabPhotosCount: ["{count}"],
      method_qr: ["{who}"],
      method_code: ["{who}"],
      method_unknown: ["{who}"],
      capturedAt: ["{time}"],
      gpsFixAt: ["{time}"],
      gpsAccuracy: ["{meters}"],
      fromListing: ["{km}"],
      fromDestination: ["{km}"],
      messageFromTo: ["{from}", "{to}"],
    };
    for (const locale of locales) {
      for (const [key, names] of Object.entries(placeholders)) {
        for (const name of names) {
          expect([locale, key, t(`evidence.${key}`, locale).includes(name)]).toEqual([locale, key, true]);
        }
      }
    }
  });
});

/* ESC-24: the legs (transport leg, ledger view, per-leg verdict) and the stuck orders page. */
describe("legs and stuck order strings exist in every locale", () => {
  const keys = [
    ...Object.keys(en.legs).map((k) => `legs.${k}`),
    ...Object.keys(en.stuckOrders).map((k) => `stuckOrders.${k}`),
    "nav.stuckOrders",
    "disputes.verdict_partial_refund",
    "errors.ADMIN_021",
  ];
  for (const locale of locales) {
    it(`${locale} has every legs and stuckOrders key`, () => {
      const missing = keys.filter((key) => t(key, locale) === key);
      expect(missing).toEqual([]);
    });
  }

  it("keeps the placeholders the pages fill in", () => {
    for (const locale of locales) {
      expect(t("legs.splitHeld", locale)).toContain("{amount}");
      expect(t("stuckOrders.ageHours", locale)).toContain("{hours}");
      expect(t("stuckOrders.ageDays", locale)).toContain("{days}");
    }
  });

  it("labels every value the server sends", () => {
    const sent = [
      ...["held", "released", "refunded", "paid", "pending", "blocked", "manual_queue", "none"].map((s) => `legs.truckerState_${s}`),
      ...["no_trucker", "profile_missing", "phone_unverified", "fayda_required", "trucker_mismatch"].map((r) => `legs.block_${r}`),
      ...["crop", "transport", "commission"].map((l) => `legs.leg_${l}`),
      ...["held", "released", "refunded", "kept"].map((s) => `legs.legState_${s}`),
      ...["release", "refund", "verdict", "shift", "topup"].map((k) => `legs.kind_${k}`),
      ...["pending", "sent", "done", "failed", "manual"].map((s) => `legs.rowStatus_${s}`),
      ...["PAYOUT_NOT_SUPPORTED", "GATEWAY_REF_MISSING", "GATEWAY_OUTCOME_UNKNOWN", "GATEWAY_REFUSED_3", "PAYEE_NOT_VERIFIED"].map(
        (r) => `legs.manual_${r}`,
      ),
      ...[
        "hold_cap", "farmer_response", "trucker_response", "buyer_choice", "pickup_overdue", "pickup_waiting",
        // ESC-34: the judgement's deadline kind and its queue reasons.
        "pickup_judgement", "both_present_no_scan", "unchecked_check_in", "late_pickup_evidence",
        // ESC-36: T8 and T9 (deadline kinds and queue reasons of the same names).
        "delivery_overdue", "silent_buyer", "dropoff_out_of_range",
      ].map((r) => `stuckOrders.reason_${r}`),
    ];
    for (const locale of locales) {
      expect(sent.filter((key) => t(key, locale) === key)).toEqual([]);
    }
  });
});

/* FUP-173: ADMIN_014 (an invalid verdict request) names the three verdicts by the labels the pages show. */
describe("ADMIN_014 names the three verdicts", () => {
  for (const locale of locales) {
    it(`${locale}`, () => {
      const text = t("errors.ADMIN_014", locale);
      for (const label of ["disputes.farmerWins", "disputes.buyerWins", "legs.decidePerLeg"]) {
        expect(text).toContain(t(label, locale));
      }
      expect(text).toContain("10");
      expect(text).toContain("500");
    });
  }
});

/* FUP-287: the pickup judgement's evidence and its re-open, every key in every locale. */
describe("pickup judgement strings exist in every locale", () => {
  const flatten = (prefix: string, value: unknown): string[] =>
    typeof value === "string"
      ? [prefix]
      : Object.entries(value as Record<string, unknown>).flatMap(([k, v]) => flatten(`${prefix}.${k}`, v));
  const keys = [
    ...flatten("pickup", en.pickup),
    ...[
      "PICKUP_REOPEN_INVALID",
      "PICKUP_REOPEN_NOT_ALLOWED",
      "PICKUP_REOPEN_CHANGED",
      "PICKUP_REOPEN_MONEY_NOT_HELD",
      // FUP-330
      "PICKUP_REOPEN_TRIP_UNAVAILABLE",
    ].map((code) => `errors.${code}`),
  ];
  for (const locale of locales) {
    it(`${locale} has every pickup key and the codes`, () => {
      const missing = keys.filter((key) => t(key, locale) === key);
      expect(missing).toEqual([]);
    });
  }

  it("labels every judgement and exit the server sends, and keeps the placeholders", () => {
    const sent = [
      ...["pending", "scanned", "trucker_no_show", "farmer_no_show", "buyer_no_show", "both_present_no_scan", "unchecked_check_in"].map(
        (j) => `pickup.judgement_${j}`,
      ),
      ...["pending", "handoff_confirmed"].map((e) => `pickup.exit_${e}`),
    ];
    for (const locale of locales) {
      expect(sent.filter((key) => t(key, locale) === key)).toEqual([]);
      expect(t("pickup.reopen.hoursOption", locale)).toContain("{hours}");
      expect(t("pickup.reopen.confirmPending", locale)).toContain("{hours}");
      // FUP-330: the trucker no-show re-open's confirm, and a line for every noShowEvent the server sends.
      expect(t("pickup.noShowReopen.confirmPending", locale)).toContain("{hours}");
      expect(NO_SHOW_EVENTS.map((e) => `pickup.noShowEvent_${e}`).filter((key) => t(key, locale) === key)).toEqual([]);
    }
  });
});

/* FUP-604 and FUP-420: the drop-off check-in card, the mocked fix line, and the profile history's older pages. */
describe("drop-off evidence and profile history strings exist in every locale", () => {
  const keys = [
    ...Object.keys(en.dropoff).map((k) => `dropoff.${k}`),
    "pickup.mocked",
    "users.profileHistoryLoadOlder",
    "users.profileHistoryOlderFailed",
  ];
  for (const locale of locales) {
    it(`${locale} has every key`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }
});

/* The admin commission change of one unpaid order: every form text, the rate row, the error codes and the timeline
 * label in every locale, with the placeholders the form fills in. */
describe("commission change strings exist in every locale", () => {
  const keys = [
    ...Object.keys(en.commission).map((k) => `commission.${k}`),
    "transactions.commissionRate",
    "transactions.action_admin_commission_changed",
    "errors.COMMISSION_CHANGE_INVALID",
    "errors.COMMISSION_CHANGE_NOT_ALLOWED",
    "errors.COMMISSION_CHANGE_CHANGED",
  ];
  const placeholders: Record<string, string[]> = {
    "commission.current": ["{rate}", "{amount}", "{total}"],
    "commission.preview": ["{amount}", "{total}"],
    "commission.confirmText": ["{fromRate}", "{toRate}", "{fromTotal}", "{toTotal}"],
    "commission.done": ["{rate}", "{total}"],
  };

  for (const locale of locales) {
    it(`${locale} has every key and keeps the placeholders`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
      for (const [key, names] of Object.entries(placeholders)) {
        for (const name of names) expect(t(key, locale)).toContain(name);
      }
    });
  }
});

/* FUP-339: the extension of the drop-off deadline: every form text, the card rows, the error codes and the timeline
 * label in every locale, with the placeholders the form and the card fill in. */
describe("drop-off extension strings exist in every locale", () => {
  const keys = [
    ...Object.keys(en.dropoffExtend).map((k) => `dropoffExtend.${k}`),
    "transactions.action_dropoff_deadline_extended",
    "errors.DROPOFF_EXTEND_INVALID",
    "errors.DROPOFF_EXTEND_NOT_ALLOWED",
    "errors.DROPOFF_EXTEND_CHANGED",
  ];
  const placeholders: Record<string, string[]> = {
    "dropoff.extensionValue": ["{hours}", "{from}", "{to}"],
    "dropoffExtend.hoursOption": ["{hours}"],
    "dropoffExtend.confirmQuestion": ["{hours}"],
    "dropoffExtend.done": ["{deadline}"],
  };

  for (const locale of locales) {
    it(`${locale} has every key and keeps the placeholders`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
      for (const [key, names] of Object.entries(placeholders)) {
        for (const name of names) expect(t(key, locale)).toContain(name);
      }
    });
  }
});

/* The Manual page: its nav label, every page text and the unknown-chapter refusal in every locale.
 * The manual itself is English and comes from the admin API, never from these files. */
describe("manual strings exist in every locale", () => {
  const keys = [...Object.keys(en.manual).map((k) => `manual.${k}`), "nav.manual", "errors.ADMIN_022"];

  for (const locale of locales) {
    it(`${locale} has every key`, () => {
      expect(keys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }
});

/* Lite mode (specs/contracts/lite-mode.md): the keys only a Lite build or a user report reads. */
describe("Lite mode strings exist in every locale", () => {
  const liteKeys = [
    "dashboard.totalUsers",
    "dashboard.farmers",
    "dashboard.truckers",
    "dashboard.buyers",
    "dashboard.activeListings",
    "dashboard.requests",
    "fraud.subtitleLite",
    "listingReports.user",
    "listingReports.reportedUser",
  ];
  for (const locale of locales) {
    it(`${locale} has every Lite key`, () => {
      expect(liteKeys.filter((key) => t(key, locale) === key)).toEqual([]);
    });
  }
});
