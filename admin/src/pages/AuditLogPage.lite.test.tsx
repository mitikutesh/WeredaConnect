import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { AuditLogPage } from "./AuditLogPage";

/* Lite (specs/contracts/lite-mode.md): the Lite stack has no /admin/escrows routes, and the audit log is
 * routed there. The page runs on the real hooks here, over a fake api, so the requests it makes are what
 * is checked: AuditLogPage.test.tsx stubs the hooks and cannot see them. */

const api = vi.hoisted(() => ({ get: vi.fn() }));

vi.mock("@/lib/api", () => ({ api }));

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

const UNIFIED = {
  entries: [
    {
      entityType: "fraud",
      entityId: "c2lnbmFsLTE",
      action: "fraud_reject",
      actor: "admin-1",
      toState: "reject",
      timestamp: "2026-11-02T07:59:59.0000000Z",
    },
  ],
};

const ESCROW = {
  auditEntries: [
    {
      escrowId: "escrow-1",
      action: "hold_success",
      actor: "system",
      fromState: "initiated",
      toState: "escrowed",
      timestamp: "2026-11-02T07:00:00.0000000Z",
    },
  ],
};

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <AuditLogPage />
    </QueryClientProvider>,
  );
}

const paths = () => api.get.mock.calls.map((call) => call[0] as string);

beforeEach(() => {
  api.get.mockReset();
});

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("AuditLogPage in Lite mode", () => {
  beforeEach(() => {
    vi.stubEnv("VITE_LITE", "true");
    // The escrow trail would never answer: a page that waited for it would stay on "Loading...".
    api.get.mockImplementation((path: string) =>
      path === "/admin/audit" ? Promise.resolve(UNIFIED) : new Promise(() => {}),
    );
  });

  it("asks for the unified trail only, never for an escrow route", async () => {
    renderPage();

    await waitFor(() => expect(screen.getAllByText("Fraud signal rejected (admin)").length).toBeGreaterThan(0));
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(paths()).toEqual(["/admin/audit"]);
    expect(paths().filter((path) => path.includes("escrow"))).toEqual([]);
  });

  it("shows the table as soon as the unified trail is in", async () => {
    renderPage();

    expect(screen.getByText("Loading...")).toBeTruthy();
    await waitFor(() => expect(screen.queryByText("Loading...")).toBeNull());
    expect(screen.getAllByText("Fraud signal rejected (admin)").length).toBeGreaterThan(0);
    expect(screen.getAllByText("admin-1").length).toBeGreaterThan(0);
  });
});

describe("AuditLogPage in full mode", () => {
  it("still merges the escrow trail in, from /admin/escrows/all/audit", async () => {
    api.get.mockImplementation((path: string) => Promise.resolve(path === "/admin/audit" ? UNIFIED : ESCROW));
    renderPage();

    await waitFor(() => expect(screen.getAllByText("Initiated → Held in escrow").length).toBeGreaterThan(0));
    expect(screen.getAllByText("Fraud signal rejected (admin)").length).toBeGreaterThan(0);
    expect(paths().sort()).toEqual(["/admin/audit", "/admin/escrows/all/audit"]);
  });

  it("waits for the escrow trail before it shows the table", async () => {
    api.get.mockImplementation((path: string) =>
      path === "/admin/audit" ? Promise.resolve(UNIFIED) : new Promise(() => {}),
    );
    renderPage();

    await waitFor(() => expect(paths().sort()).toEqual(["/admin/audit", "/admin/escrows/all/audit"]));
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(screen.getByText("Loading...")).toBeTruthy();
  });
});
