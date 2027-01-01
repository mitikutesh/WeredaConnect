import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { UsersPage } from "./UsersPage";

/* WC-281: the users list is paged. The page used to make one call, so it showed the first 20 users
 * the server scanned and a search found only the matches among them. The hook is mocked; the
 * English strings are real. */

const mocks = vi.hoisted(() => ({
  users: {
    data: undefined as unknown,
    isLoading: false,
    isError: false,
    hasNextPage: false,
    isFetchingNextPage: false,
    fetchNextPage: vi.fn(),
  },
  searches: [] as (string | undefined)[],
}));

vi.mock("@/hooks/useQuery", () => ({
  useUsers: (search?: string) => {
    mocks.searches.push(search);
    return mocks.users;
  },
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

function user(id: string, name: string) {
  return {
    userId: id,
    displayName: name,
    phoneNumber: "+251911000001",
    role: "farmer",
    woreda: "Adama",
    createdAt: "2026-12-01T08:00:00Z",
  };
}

function pages(...list: Record<string, unknown>[]) {
  return { pages: list, pageParams: list.map(() => null) };
}

function renderPage() {
  return render(
    <MemoryRouter>
      <UsersPage />
    </MemoryRouter>,
  );
}

describe("UsersPage", () => {
  beforeEach(() => {
    mocks.users.data = undefined;
    mocks.users.isLoading = false;
    mocks.users.isError = false;
    mocks.users.hasNextPage = false;
    mocks.users.isFetchingNextPage = false;
    mocks.users.fetchNextPage.mockReset();
    mocks.searches.length = 0;
  });

  it("shows the users of every loaded page, each once", () => {
    mocks.users.data = pages(
      { users: [user("u-1", "Abebe Kebede"), user("u-2", "Meron Alemu")], nextToken: "t1" },
      { users: [user("u-2", "Meron Alemu"), user("u-3", "Selam Traders")] },
    );

    renderPage();

    // The table draws a row twice (the desktop table and the phone cards), so a user shown once
    // appears as often as any other.
    const once = screen.getAllByText("Abebe Kebede").length;
    expect(once).toBeGreaterThan(0);
    expect(screen.getAllByText("Meron Alemu")).toHaveLength(once);
    expect(screen.getAllByText("Selam Traders")).toHaveLength(once);
    expect(screen.queryByRole("button", { name: "Load more" })).toBeNull();
  });

  it("offers Load more while the server has more users, and loads the next page", async () => {
    mocks.users.data = pages({ users: [user("u-1", "Abebe Kebede")], nextToken: "t1" });
    mocks.users.hasNextPage = true;

    renderPage();
    await userEvent.click(screen.getByRole("button", { name: "Load more" }));

    expect(mocks.users.fetchNextPage).toHaveBeenCalledTimes(1);
  });

  it("passes the typed search to the list, trimmed", async () => {
    mocks.users.data = pages({ users: [] });

    renderPage();
    await userEvent.type(screen.getByRole("textbox"), " Abebe ");

    expect(mocks.searches[0]).toBeUndefined();
    await waitFor(() => expect(mocks.searches[mocks.searches.length - 1]).toBe("Abebe"));
    // Sent once the typing stopped, never a read per keystroke.
    expect(new Set(mocks.searches)).toEqual(new Set([undefined, "Abebe"]));
  });

  it("says a search can go on when nothing matched in the users read so far", () => {
    mocks.users.data = pages({ users: [], nextToken: "t1" });
    mocks.users.hasNextPage = true;

    renderPage();

    expect(screen.getByRole("status").textContent).toBe(
      "No match among the users read so far. Load more to keep searching.",
    );
    expect(screen.getByRole("button", { name: "Load more" })).toBeTruthy();
  });

  it("says when the users could not be loaded", () => {
    mocks.users.isError = true;

    renderPage();

    expect(screen.getByRole("alert").textContent).toBe("The users could not be loaded. Reload the page.");
  });
});
