import { act, render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter, Route, Routes } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { UserDetailPage } from "./UserDetailPage";

/* FRD-05: the Fraud Review page has its own wording for ADMIN_006 and ADMIN_007; the user page keeps
 * the shared errors.* text for its own answers. The hooks are mocked; the English strings are real. */

type MutateOptions = { onError?: (err: unknown) => void; onSuccess?: (res: unknown) => void };

/* FUP-420: what the older history query answers once the admin asks for it (an infinite query's fields). */
type OlderState = {
  data?: { pages: { edits: unknown[]; more: boolean }[] };
  isError: boolean;
  isFetching: boolean;
  hasNextPage: boolean;
  fetchNextPage: () => void;
  refetch: () => void;
};

const idle = (): OlderState => ({
  data: undefined,
  isError: false,
  isFetching: false,
  hasNextPage: false,
  fetchNextPage: vi.fn(),
  refetch: vi.fn(),
});

const mocks = vi.hoisted(() => ({
  mutate: vi.fn<(vars: unknown, opts?: MutateOptions) => void>(),
  detail: { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: false } } as Record<
    string,
    unknown
  >,
  older: undefined as unknown,
  olderCalls: [] as { id: string; before: string | null; enabled: boolean }[],
}));

vi.mock("@/hooks/useQuery", () => ({
  useUserDetail: () => ({ data: mocks.detail, isLoading: false }),
  useUserAction: () => ({ mutate: mocks.mutate, isPending: false }),
  useOlderProfileHistory: (id: string, before: string | null, enabled: boolean) => {
    mocks.olderCalls.push({ id, before, enabled });
    return enabled ? mocks.older : idle();
  },
}));

/* ESC-32: the reputation panel has its own tests (ReputationPanel.test.tsx); here it only has to be on the page. */
vi.mock("@/components/reputation/ReputationPanel", () => ({
  ReputationPanel: ({ userId }: { userId: string }) => <div data-testid="reputation-panel">{userId}</div>,
}));

function renderPage() {
  render(
    <MemoryRouter initialEntries={["/users/user-1"]}>
      <Routes>
        <Route path="/users/:id" element={<UserDetailPage />} />
      </Routes>
    </MemoryRouter>,
  );
}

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

describe("UserDetailPage", () => {
  beforeEach(() => {
    mocks.mutate.mockReset();
    mocks.detail = { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: false } };
    mocks.older = idle();
    mocks.olderCalls = [];
  });

  /* FRD-07: the suspend reason is admin-only; the server sends it next to the user. */
  it("shows why a suspended account is suspended, labelling the Fraud Review reject", () => {
    mocks.detail = {
      user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: true },
      suspendReason: "fraud_confirmed",
    };
    renderPage();

    expect(screen.getByText("Suspend reason")).toBeTruthy();
    expect(screen.getByText("Fraud confirmed in Fraud Review")).toBeTruthy();
  });

  it("shows a free-text reason as the admin typed it", () => {
    mocks.detail = {
      user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: true },
      suspendReason: "reported by phone",
    };
    renderPage();

    expect(screen.getByText("reported by phone")).toBeTruthy();
  });

  it("shows the reputation panel of the user on the page", () => {
    renderPage();

    expect(screen.getByTestId("reputation-panel").textContent).toBe("user-1");
  });

  it("shows no reason for an active account", () => {
    mocks.detail = { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: false } };
    renderPage();

    expect(screen.queryByText("Suspend reason")).toBeNull();
  });

  it("shows the shared text for a user that was not found, not the Fraud Review wording", async () => {
    const user = userEvent.setup();
    render(
      <MemoryRouter initialEntries={["/users/user-1"]}>
        <Routes>
          <Route path="/users/:id" element={<UserDetailPage />} />
        </Routes>
      </MemoryRouter>,
    );

    await user.click(screen.getByRole("button", { name: "Verify" }));
    const [, opts] = mocks.mutate.mock.calls[0];
    act(() => opts?.onError?.({ code: "ADMIN_007", status: 404 }));

    expect(screen.getByText("Action failed. Please try again.")).toBeTruthy();
    expect(screen.queryByText(/signal/)).toBeNull();
  });

  /* FUP-317: the name history from the profile edit audit rows, newest first as the server sends it. */
  describe("profile history", () => {
    const liveUser = {
      userId: "user-1",
      displayName: "Abebe Kebede Tola",
      phoneNumber: "+251911000001",
      role: "buyer",
      suspended: false,
    };

    function historyItems() {
      const list = screen.getByRole("list", { name: "Profile history" });
      return within(list).getAllByRole("listitem");
    }

    it("lists each edit with the old and the new value of every changed field", () => {
      mocks.detail = {
        user: liveUser,
        profileHistory: [
          {
            editedAt: "2026-11-13T09:00:00.000Z",
            actor: "user-1",
            changes: [
              { field: "displayName", from: "Abebe K.", to: "Abebe Kebede Tola" },
              { field: "companyName", from: "Old Traders", to: "Meki Grain Traders" },
            ],
          },
          {
            editedAt: "2026-11-01T09:00:00.000Z",
            actor: "user-1",
            changes: [
              { field: "displayName", from: "Abebe", to: "Abebe K." },
              { field: "woreda", from: "Adama", to: "Meki" },
            ],
          },
        ],
        profileHistoryMore: false,
      };
      renderPage();

      const items = historyItems();
      expect(items).toHaveLength(2);
      expect(items[0].textContent).toContain("Name");
      expect(items[0].textContent).toContain("Abebe K. → Abebe Kebede Tola");
      expect(items[0].textContent).toContain("Company name");
      expect(items[0].textContent).toContain("Old Traders → Meki Grain Traders");
      expect(items[0].textContent).toContain("13 Nov 2026");
      expect(items[1].textContent).toContain("Abebe → Abebe K.");
      expect(items[1].textContent).toContain("Woreda");
      expect(items[1].textContent).toContain("Adama → Meki");
      expect(screen.queryByRole("button", { name: "Load older edits" })).toBeNull();
    });

    it("shows (none) for a field the account never had", () => {
      mocks.detail = {
        user: liveUser,
        profileHistory: [{ editedAt: "2026-11-13T09:00:00.000Z", actor: "user-1", changes: [{ field: "woreda", to: "Meki" }] }],
        profileHistoryMore: false,
      };
      renderPage();

      expect(historyItems()[0].textContent).toContain("(none) → Meki");
    });

    /* FUP-420: older edits 50 at a time, each page read before the oldest edit shown. */
    const olderEdit = {
      editedAt: "2026-10-01T09:00:00.000Z",
      actor: "user-1",
      changes: [{ field: "displayName", from: "Abebe", to: "Abebe K." }],
    };

    function withMore() {
      mocks.detail = {
        user: liveUser,
        profileHistory: [{ editedAt: "2026-11-13T09:00:00.000Z", actor: "user-1", changes: [] }],
        profileHistoryMore: true,
      };
    }

    it("reads nothing older until the admin asks, then reads before the oldest edit shown", async () => {
      const user = userEvent.setup();
      withMore();
      mocks.older = { ...idle(), data: { pages: [{ edits: [olderEdit], more: false }] } };
      renderPage();

      expect(screen.getByText("Details not available.")).toBeTruthy();
      expect(mocks.olderCalls.every((call) => !call.enabled)).toBe(true);
      await user.click(screen.getByRole("button", { name: "Load older edits" }));

      expect(mocks.olderCalls.at(-1)).toEqual({ id: "user-1", before: "2026-11-13T09:00:00.000Z", enabled: true });
      const items = historyItems();
      expect(items).toHaveLength(2);
      expect(items[1].textContent).toContain("Abebe → Abebe K.");
      expect(items[1].textContent).toContain("1 Oct 2026");
      // That was the first edit: nothing older to load.
      expect(screen.queryByRole("button", { name: "Load older edits" })).toBeNull();
    });

    it("keeps offering older edits while the server says there are more", async () => {
      const user = userEvent.setup();
      withMore();
      const fetchNextPage = vi.fn();
      mocks.older = { ...idle(), data: { pages: [{ edits: [olderEdit], more: true }] }, hasNextPage: true, fetchNextPage };
      renderPage();

      await user.click(screen.getByRole("button", { name: "Load older edits" }));
      await user.click(screen.getByRole("button", { name: "Load older edits" }));

      expect(fetchNextPage).toHaveBeenCalledTimes(1);
    });

    it("shows the button as loading while a page is read", async () => {
      const user = userEvent.setup();
      withMore();
      mocks.older = { ...idle(), isFetching: true };
      renderPage();

      await user.click(screen.getByRole("button", { name: "Load older edits" }));

      expect((screen.getByRole("button", { name: "Loading..." }) as HTMLButtonElement).disabled).toBe(true);
    });

    it("says when older edits could not be loaded, and tries again on the button", async () => {
      const user = userEvent.setup();
      withMore();
      const refetch = vi.fn();
      mocks.older = { ...idle(), isError: true, refetch };
      renderPage();

      await user.click(screen.getByRole("button", { name: "Load older edits" }));
      expect(screen.getByRole("alert").textContent).toBe("Older edits could not be loaded.");
      await user.click(screen.getByRole("button", { name: "Load older edits" }));

      expect(refetch).toHaveBeenCalledTimes(1);
      // The first page stays listed.
      expect(historyItems()).toHaveLength(1);
    });

    it("offers no older edits on a deleted account", () => {
      mocks.detail = { user: liveUser, profileHistoryHidden: true, profileHistoryMore: true };
      renderPage();

      expect(screen.queryByRole("button", { name: "Load older edits" })).toBeNull();
    });

    it.each([
      ["am", "የቆዩ ለውጦችን ጫን"],
      ["om", "Jijjiirama durii fe'i"],
    ] as const)("names the button in %s", async (locale, label) => {
      const { t } = await import("@/lib/i18n");
      expect(t("users.profileHistoryLoadOlder", locale)).toBe(label);
      expect(t("users.profileHistoryOlderFailed", locale)).not.toBe("users.profileHistoryOlderFailed");
    });

    it("says there are no edits", () => {
      mocks.detail = { user: liveUser, profileHistory: [], profileHistoryMore: false };
      renderPage();

      expect(screen.getByText("No profile edits.")).toBeTruthy();
    });

    it("says the history could not be loaded when the server left it out", () => {
      mocks.detail = { user: liveUser };
      renderPage();

      expect(screen.getByText("Profile history could not be loaded.")).toBeTruthy();
    });

    it("shows no old names on a deleted account", () => {
      mocks.detail = {
        user: { userId: "user-1", role: "buyer", suspended: false },
        profileHistory: [
          { editedAt: "2026-11-13T09:00:00.000Z", actor: "user-1", changes: [{ field: "displayName", from: "Abebe", to: "Abebe K." }] },
        ],
        profileHistoryMore: false,
      };
      renderPage();

      expect(screen.getByText("Not shown for a deleted account.")).toBeTruthy();
      expect(screen.queryByText(/Abebe/)).toBeNull();
    });

    it("says the history is withheld while a deletion runs, not that it failed to load", () => {
      /* deletionState in_progress: the phone is still on the row, so only the server knows; it says so. */
      mocks.detail = { user: liveUser, profileHistoryHidden: true };
      renderPage();

      expect(screen.getByText("Not shown for a deleted account.")).toBeTruthy();
      expect(screen.queryByText("Profile history could not be loaded.")).toBeNull();
    });
  });
});

/* Lite (specs/contracts/lite-mode.md): no Fayda, so nothing to verify, and no transactions. */
describe("UserDetailPage in Lite mode", () => {
  beforeEach(() => {
    mocks.mutate.mockReset();
    mocks.detail = { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: false } };
    mocks.older = idle();
    mocks.olderCalls = [];
  });

  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it("keeps Verify and the transaction history card in full mode", () => {
    renderPage();

    expect(screen.getByRole("button", { name: "Verify" })).toBeTruthy();
    expect(screen.getByText("Transaction History")).toBeTruthy();
  });

  it("hides Verify and the transaction history card in Lite, and keeps Suspend", () => {
    vi.stubEnv("VITE_LITE", "true");
    renderPage();

    expect(screen.queryByRole("button", { name: "Verify" })).toBeNull();
    expect(screen.queryByText("Transaction History")).toBeNull();
    expect(screen.getByRole("button", { name: "Suspend" })).toBeTruthy();
    expect(screen.getByTestId("reputation-panel").textContent).toBe("user-1");
    expect(screen.queryByRole("button", { name: "Hide listings again" })).toBeNull();
  });

  /* WC-281: the server's answer to the last action, as the mutation hands it to the page. */
  function answer(res: unknown) {
    const opts = mocks.mutate.mock.calls[mocks.mutate.mock.calls.length - 1][1];
    act(() => opts?.onSuccess?.(res));
  }

  it("warns when a suspension could not hide the listings, and sends the same action again", async () => {
    vi.stubEnv("VITE_LITE", "true");
    renderPage();

    await userEvent.click(screen.getByRole("button", { name: "Suspend" }));
    answer({ status: "completed", listingsLeft: true });

    expect(screen.getByRole("alert").textContent).toContain("listings could not be hidden or shown");
    await userEvent.click(within(screen.getByRole("alert")).getByRole("button", { name: "Try again" }));

    expect(mocks.mutate).toHaveBeenCalledTimes(2);
    expect(mocks.mutate.mock.calls[1][0]).toEqual({ id: "user-1", action: { action: "suspend" } });
    answer({ status: "completed" });
    expect(screen.queryByRole("alert")).toBeNull();
    expect(screen.getByRole("status").textContent).toBe("This user's listings are hidden from buyers.");
  });

  it("offers the same unsuspend again when the listings could not be shown", async () => {
    vi.stubEnv("VITE_LITE", "true");
    mocks.detail = { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: true } };
    renderPage();

    await userEvent.click(screen.getByRole("button", { name: "Activate" }));
    answer({ status: "completed", listingsLeft: true });
    await userEvent.click(within(screen.getByRole("alert")).getByRole("button", { name: "Try again" }));

    expect(mocks.mutate.mock.calls[1][0]).toEqual({ id: "user-1", action: { action: "unsuspend" } });
    answer({ status: "completed" });
    expect(screen.queryByRole("alert")).toBeNull();
    expect(screen.queryByRole("status")).toBeNull();
  });

  it("shows no warning after an action whose listings followed", async () => {
    vi.stubEnv("VITE_LITE", "true");
    renderPage();

    await userEvent.click(screen.getByRole("button", { name: "Suspend" }));
    answer({ status: "completed" });

    expect(screen.queryByRole("alert")).toBeNull();
    expect(screen.queryByRole("status")).toBeNull();
  });

  it("lets the admin hide the listings of a user who is already suspended, without unsuspending", async () => {
    vi.stubEnv("VITE_LITE", "true");
    mocks.detail = { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: true } };
    renderPage();

    await userEvent.click(screen.getByRole("button", { name: "Hide listings again" }));

    expect(mocks.mutate).toHaveBeenCalledTimes(1);
    expect(mocks.mutate.mock.calls[0][0]).toEqual({ id: "user-1", action: { action: "suspend" } });
    answer({ status: "completed" });
    expect(screen.getByRole("status").textContent).toBe("This user's listings are hidden from buyers.");
  });

  it("offers no listing button outside Lite", () => {
    mocks.detail = { user: { userId: "user-1", displayName: "Abebe", role: "farmer", suspended: true } };
    renderPage();

    expect(screen.queryByRole("button", { name: "Hide listings again" })).toBeNull();
  });
});
