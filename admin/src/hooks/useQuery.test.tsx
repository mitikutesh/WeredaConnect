import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { renderHook, waitFor } from "@testing-library/react";
import type { ReactNode } from "react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import {
  MANUAL_PAYOUTS_REFRESH_MS,
  useChangeCommission,
  useFraudSignals,
  useHeldEscrows,
  useManualPayoutClaim,
  useManualPayouts,
  useOlderProfileHistory,
  useSettleHeldEscrow,
} from "./useQuery";

/* FRD-07: what the Fraud Review hooks send. The release and refund of a held escrow go through the
 * escrow routes (fraud-detection-architecture.md section 18.3), so their bodies must carry what those
 * routes validate: escrowId, trigger, a release deliveryId, an idempotency key of four parts, a reason. */

const api = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
}));

vi.mock("@/lib/api", () => ({ api }));

function wrapper() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
  return ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
}

describe("Fraud Review hooks", () => {
  beforeEach(() => {
    api.get.mockReset();
    api.post.mockReset();
    api.get.mockResolvedValue({ signals: [], users: [], escrows: [] });
    api.post.mockResolvedValue({ status: "completed" });
  });

  it("reads one status of the fraud signals, 50 a page, and passes the next token on", async () => {
    api.get.mockResolvedValueOnce({ signals: [], users: [], nextToken: "tok/1+" });
    const { result } = renderHook(() => useFraudSignals("reviewed"), { wrapper: wrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(api.get).toHaveBeenLastCalledWith("/admin/fraud-signals?status=reviewed&limit=50");

    await result.current.fetchNextPage();
    expect(api.get).toHaveBeenLastCalledWith("/admin/fraud-signals?status=reviewed&limit=50&nextToken=tok%2F1%2B");
  });

  it("reads the held queue from its own route", async () => {
    const { result } = renderHook(() => useHeldEscrows(), { wrapper: wrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(api.get).toHaveBeenLastCalledWith("/admin/escrows/held?limit=50");
  });

  it("releases a held escrow through /escrow/release as an admin override with the reason", async () => {
    const { result } = renderHook(() => useSettleHeldEscrow(), { wrapper: wrapper() });
    await result.current.mutateAsync({
      escrow: { escrowId: "escrow-order-ord-9", deliveryId: "del-9", orderId: "ord-9" },
      op: "release",
      reason: "Checked with the buyer.",
    });

    const [path, body] = api.post.mock.calls[0];
    expect(path).toBe("/escrow/release");
    expect(body).toMatchObject({
      escrowId: "escrow-order-ord-9",
      trigger: "admin_override",
      deliveryId: "del-9",
      reason: "Checked with the buyer.",
    });
    expect(body.idempotencyKey).toMatch(/^admin:escrow-order-ord-9:release:\d+$/);
  });

  it("a release of an escrow without a delivery still sends a delivery reference", async () => {
    const { result } = renderHook(() => useSettleHeldEscrow(), { wrapper: wrapper() });
    await result.current.mutateAsync({
      escrow: { escrowId: "escrow-order-ord-9", deliveryId: "", orderId: "ord-9" },
      op: "release",
      reason: "Self-pickup collected.",
    });

    expect(api.post.mock.calls[0][1].deliveryId).toBe("ord-9");
  });

  it("refunds a held escrow through /escrow/refund with the reason and no delivery", async () => {
    const { result } = renderHook(() => useSettleHeldEscrow(), { wrapper: wrapper() });
    await result.current.mutateAsync({
      escrow: { escrowId: "escrow-order-ord-9", deliveryId: "del-9" },
      op: "refund",
      reason: "Goods never sent.",
    });

    const [path, body] = api.post.mock.calls[0];
    expect(path).toBe("/escrow/refund");
    expect(body).toEqual({
      escrowId: "escrow-order-ord-9",
      trigger: "admin_override",
      idempotencyKey: expect.stringMatching(/^admin:escrow-order-ord-9:refund:\d+$/),
      reason: "Goods never sent.",
    });
  });
});

describe("Manual payout claim hook (FUP-05)", () => {
  beforeEach(() => {
    api.post.mockReset();
    api.post.mockResolvedValue({ claimed: true });
  });

  it("reloads the queue every 30 seconds while the page is open, so other admins' claims show up", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      api.get.mockReset();
      api.get.mockResolvedValue({ payouts: [] });
      const { result } = renderHook(() => useManualPayouts(), { wrapper: wrapper() });
      await waitFor(() => expect(result.current.isSuccess).toBe(true));
      expect(MANUAL_PAYOUTS_REFRESH_MS).toBe(30_000);
      expect(api.get).toHaveBeenCalledTimes(1);

      await vi.advanceTimersByTimeAsync(MANUAL_PAYOUTS_REFRESH_MS);

      await waitFor(() => expect(api.get).toHaveBeenCalledTimes(2));
      expect(api.get).toHaveBeenLastCalledWith("/admin/payouts/manual?limit=50");
    } finally {
      vi.useRealTimers();
    }
  });

  it.each(["claim", "unclaim"] as const)("posts %s to the leg's route, a ledger ref URL-encoded, with no body", async (action) => {
    const { result } = renderHook(() => useManualPayoutClaim(), { wrapper: wrapper() });
    await result.current.mutateAsync({ escrowId: "escrow-order-ord-9", ref: "release#farmer", action });

    expect(api.post).toHaveBeenCalledWith(`/admin/payouts/escrow-order-ord-9/release%23farmer/${action}`);
  });
});

/* The admin commission change of one unpaid order (order-lifecycle.md 2.26.0). */
describe("Commission change hook", () => {
  beforeEach(() => {
    api.post.mockReset();
  });

  it.each([
    ["answers", () => api.post.mockResolvedValue({ alreadyApplied: false, commissionRate: 0.025 })],
    ["is refused", () => api.post.mockRejectedValue(Object.assign(new Error("changed"), { code: "COMMISSION_CHANGE_CHANGED" }))],
  ])(
    "posts the rate, reason and version to the order's route, and reloads the transactions, orders and audit when the server %s",
    async (_outcome, arrange) => {
      arrange();
      const client = new QueryClient({ defaultOptions: { mutations: { retry: false } } });
      const invalidate = vi.spyOn(client, "invalidateQueries");
      const { result } = renderHook(() => useChangeCommission(), {
        wrapper: ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>,
      });

      await result.current
        .mutateAsync({ orderId: "ord 7/x", commissionRate: 0.025, reason: "Agreed with the buyer.", expectedVersion: 4 })
        .catch(() => undefined);

      expect(api.post).toHaveBeenCalledWith("/admin/orders/ord%207%2Fx/commission", {
        commissionRate: 0.025,
        reason: "Agreed with the buyer.",
        expectedVersion: 4,
      });
      await waitFor(() => expect(invalidate).toHaveBeenCalledTimes(3));
      expect(invalidate.mock.calls.map(([filters]) => filters?.queryKey)).toEqual([
        ["admin", "transactions"],
        ["admin", "orders"],
        ["admin", "audit"],
      ]);
    },
  );
});

/* FUP-420 (user-entity.md 2.5.0): the profile edits older than the user detail's first page, on demand. */
describe("Older profile history hook", () => {
  const edit = (editedAt: string) => ({ editedAt, actor: "user-1", changes: [] });

  beforeEach(() => {
    api.get.mockReset();
  });

  it("reads nothing until asked", () => {
    renderHook(() => useOlderProfileHistory("user-1", "2026-11-13T09:00:00.0000000Z", false), { wrapper: wrapper() });
    expect(api.get).not.toHaveBeenCalled();
  });

  it("reads each page before the oldest edit shown, until the server says there are no more", async () => {
    api.get
      .mockResolvedValueOnce({ user: {}, profileHistory: [edit("2026-11-12T09:00:00.0000000Z"), edit("2026-11-11T09:00:00.0000000Z")], profileHistoryMore: true })
      .mockResolvedValueOnce({ user: {}, profileHistory: [edit("2026-11-10T09:00:00.0000000Z")], profileHistoryMore: false });
    const { result } = renderHook(() => useOlderProfileHistory("user 1", "2026-11-13T09:00:00.0000000Z", true), {
      wrapper: wrapper(),
    });

    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(api.get).toHaveBeenLastCalledWith("/admin/users/user%201?profileHistoryBefore=2026-11-13T09%3A00%3A00.0000000Z");
    expect(result.current.hasNextPage).toBe(true);

    await result.current.fetchNextPage();
    expect(api.get).toHaveBeenLastCalledWith("/admin/users/user%201?profileHistoryBefore=2026-11-11T09%3A00%3A00.0000000Z");
    await waitFor(() => expect(result.current.hasNextPage).toBe(false));
    expect(result.current.data?.pages.flatMap((page) => page.edits.map((e) => e.editedAt))).toEqual([
      "2026-11-12T09:00:00.0000000Z",
      "2026-11-11T09:00:00.0000000Z",
      "2026-11-10T09:00:00.0000000Z",
    ]);
  });

  it("takes a page the server answered without the history as a failed read", async () => {
    api.get.mockResolvedValueOnce({ user: {} });
    const { result } = renderHook(() => useOlderProfileHistory("user-1", "2026-11-13T09:00:00.0000000Z", true), {
      wrapper: wrapper(),
    });

    await waitFor(() => expect(result.current.isError).toBe(true));
  });

  it("takes a server that ignored the cursor as a failed read, never the same edits again", async () => {
    // A server deployed before user-entity.md 2.5.0 answers the first page again, with more still true.
    const firstPage = {
      user: {},
      profileHistory: [edit("2026-11-20T09:00:00.0000000Z"), edit("2026-11-13T09:00:00.0000000Z")],
      profileHistoryMore: true,
    };
    api.get.mockResolvedValue(firstPage);
    const { result } = renderHook(() => useOlderProfileHistory("user-1", "2026-11-13T09:00:00.0000000Z", true), {
      wrapper: wrapper(),
    });

    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.data).toBeUndefined();
    expect(result.current.hasNextPage).toBe(false);
  });
});
