import { render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { DashboardPage } from "./DashboardPage";

/* The dashboard cards, full and Lite (specs/contracts/lite-mode.md). The hook is mocked; the English
 * strings are real, so the tests also prove the keys exist. */

const stats = {
  totalUsers: 12,
  totalFarmers: 5,
  totalTruckers: 3,
  totalBuyers: 4,
  totalOrders: 9,
  activeListings: 7,
  activeEscrows: 2,
  disputedEscrows: 1,
  heldEscrows: 1,
  fraudSignalsCount: 6,
  totalCommissions: 150,
};

vi.mock("@/hooks/useQuery", () => ({ useDashboardStats: () => ({ data: stats, isLoading: false }) }));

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

const MONEY_LABELS = ["Active Escrows", "Total Revenue", "Open Disputes", "Escrows Under Review"];
const LITE_LABELS = ["Users", "Farmers", "Truckers", "Buyers", "Active Listings", "Requests"];

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("DashboardPage", () => {
  it("shows the money cards in full mode, as before", () => {
    render(<DashboardPage />);

    for (const label of [...MONEY_LABELS, "Fraud Signals to Review"]) expect(screen.getByText(label)).toBeTruthy();
    for (const label of LITE_LABELS) expect(screen.queryByText(label)).toBeNull();
  });

  it("shows people, listings and requests in Lite, and no escrow, revenue or dispute card", () => {
    vi.stubEnv("VITE_LITE", "true");
    render(<DashboardPage />);

    const value = (label: string) => screen.getByText(label).nextElementSibling?.textContent;
    expect(value("Users")).toBe("12");
    expect(value("Farmers")).toBe("5");
    expect(value("Truckers")).toBe("3");
    expect(value("Buyers")).toBe("4");
    expect(value("Active Listings")).toBe("7");
    expect(value("Requests")).toBe("9");
    expect(value("Fraud Signals to Review")).toBe("6");
    for (const label of MONEY_LABELS) expect(screen.queryByText(label)).toBeNull();
  });
});
