import { render, screen } from "@testing-library/react";
import { MemoryRouter, Outlet } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";

import { AppRoutes } from "./App";

/* The admin router, full and Lite (specs/contracts/lite-mode.md). Every page is a stub that prints its own
 * name, so a path either reaches its page or falls through to the dashboard like any unknown path. */

vi.mock("@/hooks/useAuth", () => ({ useAuth: () => ({ isAuthenticated: true, isLoading: false }) }));
vi.mock("@/components/layout/AppShell", () => ({ AppShell: () => <Outlet /> }));
vi.mock("@/pages/LoginPage", () => ({ LoginPage: () => <div data-testid="page">Login</div> }));
vi.mock("@/pages/DashboardPage", () => ({ DashboardPage: () => <div data-testid="page">Dashboard</div> }));
vi.mock("@/pages/EscrowsPage", () => ({ EscrowsPage: () => <div data-testid="page">Escrows</div> }));
vi.mock("@/pages/EscrowDetailPage", () => ({ EscrowDetailPage: () => <div data-testid="page">EscrowDetail</div> }));
vi.mock("@/pages/DisputesPage", () => ({ DisputesPage: () => <div data-testid="page">Disputes</div> }));
vi.mock("@/pages/DisputeDetailPage", () => ({ DisputeDetailPage: () => <div data-testid="page">DisputeDetail</div> }));
vi.mock("@/pages/ManualPayoutsPage", () => ({ ManualPayoutsPage: () => <div data-testid="page">ManualPayouts</div> }));
vi.mock("@/pages/StuckOrdersPage", () => ({ StuckOrdersPage: () => <div data-testid="page">StuckOrders</div> }));
vi.mock("@/pages/UnappliedPaymentsPage", () => ({ UnappliedPaymentsPage: () => <div data-testid="page">UnappliedPayments</div> }));
vi.mock("@/pages/FraudReviewPage", () => ({ FraudReviewPage: () => <div data-testid="page">FraudReview</div> }));
vi.mock("@/pages/ListingReportsPage", () => ({ ListingReportsPage: () => <div data-testid="page">ListingReports</div> }));
vi.mock("@/pages/ReputationAppealsPage", () => ({ ReputationAppealsPage: () => <div data-testid="page">ReputationAppeals</div> }));
vi.mock("@/pages/UsersPage", () => ({ UsersPage: () => <div data-testid="page">Users</div> }));
vi.mock("@/pages/UserDetailPage", () => ({ UserDetailPage: () => <div data-testid="page">UserDetail</div> }));
vi.mock("@/pages/RevenuePage", () => ({ RevenuePage: () => <div data-testid="page">Revenue</div> }));
vi.mock("@/pages/TransactionsPage", () => ({ TransactionsPage: () => <div data-testid="page">Transactions</div> }));
vi.mock("@/pages/TransactionDetailPage", () => ({ TransactionDetailPage: () => <div data-testid="page">TransactionDetail</div> }));
vi.mock("@/pages/AnalyticsPage", () => ({ AnalyticsPage: () => <div data-testid="page">Analytics</div> }));
vi.mock("@/pages/AuditLogPage", () => ({ AuditLogPage: () => <div data-testid="page">AuditLog</div> }));
vi.mock("@/pages/SystemHealthPage", () => ({ SystemHealthPage: () => <div data-testid="page">SystemHealth</div> }));
vi.mock("@/pages/CompliancePage", () => ({ CompliancePage: () => <div data-testid="page">Compliance</div> }));
vi.mock("@/pages/ManualPage", () => ({ ManualPage: () => <div data-testid="page">Manual</div> }));

/** The pages a Lite build does not route: path, then the page the full admin shows there. */
const LITE_REMOVED: [string, string][] = [
  ["/escrows", "Escrows"],
  ["/escrows/escrow-1", "EscrowDetail"],
  ["/disputes", "Disputes"],
  ["/disputes/escrow-1", "DisputeDetail"],
  ["/payouts", "ManualPayouts"],
  ["/stuck-orders", "StuckOrders"],
  ["/unapplied-payments", "UnappliedPayments"],
  ["/reputation-appeals", "ReputationAppeals"],
  ["/revenue", "Revenue"],
  ["/transactions", "Transactions"],
  ["/transactions/order-1", "TransactionDetail"],
  ["/analytics", "Analytics"],
  ["/compliance", "Compliance"],
  // The manual is the full-app one (escrow, payouts), so Lite does not serve it.
  ["/manual", "Manual"],
  ["/manual/getting-started", "Manual"],
];

/** The pages both builds route. */
const KEPT: [string, string][] = [
  ["/", "Dashboard"],
  ["/fraud-review", "FraudReview"],
  ["/listing-reports", "ListingReports"],
  ["/users", "Users"],
  ["/users/user-1", "UserDetail"],
  ["/audit-log", "AuditLog"],
  ["/system-health", "SystemHealth"],
];

function pageAt(path: string): string | null {
  const view = render(
    <MemoryRouter initialEntries={[path]}>
      <AppRoutes />
    </MemoryRouter>,
  );
  const page = screen.getByTestId("page").textContent;
  view.unmount();
  return page;
}

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("admin routes, full mode", () => {
  it.each([...KEPT, ...LITE_REMOVED])("routes %s to its page (%s)", (path, page) => {
    expect(pageAt(path)).toBe(page);
  });

  it("stays full for any VITE_LITE value but the string true", () => {
    vi.stubEnv("VITE_LITE", "false");
    expect(pageAt("/escrows")).toBe("Escrows");
    vi.stubEnv("VITE_LITE", "1");
    expect(pageAt("/escrows")).toBe("Escrows");
  });
});

describe("admin routes, Lite mode", () => {
  it.each(LITE_REMOVED)("does not route %s (%s): the dashboard shows instead", (path) => {
    vi.stubEnv("VITE_LITE", "true");
    expect(pageAt(path)).toBe("Dashboard");
  });

  it.each(KEPT)("still routes %s to its page (%s)", (path, page) => {
    vi.stubEnv("VITE_LITE", "true");
    expect(pageAt(path)).toBe(page);
  });
});
