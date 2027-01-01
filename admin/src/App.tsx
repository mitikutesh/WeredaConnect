import { BrowserRouter, Routes, Route, Navigate } from "react-router";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { LocaleProvider } from "@/hooks/LocaleProvider";
import { AuthProvider } from "@/hooks/AuthProvider";
import { useAuth } from "@/hooks/useAuth";
import { AppShell } from "@/components/layout/AppShell";
import { LoginPage } from "@/pages/LoginPage";
import { DashboardPage } from "@/pages/DashboardPage";
import { EscrowsPage } from "@/pages/EscrowsPage";
import { EscrowDetailPage } from "@/pages/EscrowDetailPage";
import { DisputesPage } from "@/pages/DisputesPage";
import { DisputeDetailPage } from "@/pages/DisputeDetailPage";
import { ManualPayoutsPage } from "@/pages/ManualPayoutsPage";
import { StuckOrdersPage } from "@/pages/StuckOrdersPage";
import { UnappliedPaymentsPage } from "@/pages/UnappliedPaymentsPage";
import { FraudReviewPage } from "@/pages/FraudReviewPage";
import { ListingReportsPage } from "@/pages/ListingReportsPage";
import { ReputationAppealsPage } from "@/pages/ReputationAppealsPage";
import { UsersPage } from "@/pages/UsersPage";
import { UserDetailPage } from "@/pages/UserDetailPage";
import { RevenuePage } from "@/pages/RevenuePage";
import { TransactionsPage } from "@/pages/TransactionsPage";
import { TransactionDetailPage } from "@/pages/TransactionDetailPage";
import { AnalyticsPage } from "@/pages/AnalyticsPage";
import { AuditLogPage } from "@/pages/AuditLogPage";
import { SystemHealthPage } from "@/pages/SystemHealthPage";
import { CompliancePage } from "@/pages/CompliancePage";
import { ManualPage } from "@/pages/ManualPage";
import { isLite } from "@/lib/lite";
import type { ReactNode } from "react";

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 30_000,
      retry: 1,
    },
  },
});

function ProtectedRoute({ children }: { children: ReactNode }) {
  const { isAuthenticated, isLoading } = useAuth();

  if (isLoading) {
    return (
      <div className="flex h-screen items-center justify-center text-slate">
        Loading...
      </div>
    );
  }

  if (!isAuthenticated) {
    return <Navigate to="/login" replace />;
  }

  return <>{children}</>;
}

export function AppRoutes() {
  const { isAuthenticated } = useAuth();
  // Lite (lite-mode.md): the money, dispute, delivery and appeal pages are not routed, because Lite
  // has no money, disputes or deliveries to show (the server answers its money routes 404 in Lite,
  // lite-mode.md section 8). The manual goes too: it is the full-app manual (escrow, payouts). Their paths fall
  // through to the dashboard like any unknown path.
  const full = !isLite();

  return (
    <Routes>
      <Route
        path="/login"
        element={isAuthenticated ? <Navigate to="/" replace /> : <LoginPage />}
      />
      <Route
        element={
          <ProtectedRoute>
            <AppShell />
          </ProtectedRoute>
        }
      >
        <Route index element={<DashboardPage />} />
        {full && <Route path="escrows" element={<EscrowsPage />} />}
        {full && <Route path="escrows/:id" element={<EscrowDetailPage />} />}
        {full && <Route path="disputes" element={<DisputesPage />} />}
        {full && <Route path="disputes/:id" element={<DisputeDetailPage />} />}
        {full && <Route path="payouts" element={<ManualPayoutsPage />} />}
        {full && <Route path="stuck-orders" element={<StuckOrdersPage />} />}
        {full && <Route path="unapplied-payments" element={<UnappliedPaymentsPage />} />}
        <Route path="fraud-review" element={<FraudReviewPage />} />
        <Route path="listing-reports" element={<ListingReportsPage />} />
        {full && <Route path="reputation-appeals" element={<ReputationAppealsPage />} />}
        <Route path="users" element={<UsersPage />} />
        <Route path="users/:id" element={<UserDetailPage />} />
        {full && <Route path="revenue" element={<RevenuePage />} />}
        {full && <Route path="transactions" element={<TransactionsPage />} />}
        {full && <Route path="transactions/:orderId" element={<TransactionDetailPage />} />}
        {full && <Route path="analytics" element={<AnalyticsPage />} />}
        <Route path="audit-log" element={<AuditLogPage />} />
        <Route path="system-health" element={<SystemHealthPage />} />
        {full && <Route path="compliance" element={<CompliancePage />} />}
        {full && <Route path="manual" element={<ManualPage />} />}
        {full && <Route path="manual/:slug" element={<ManualPage />} />}
      </Route>
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}

export default function App() {
  return (
    <QueryClientProvider client={queryClient}>
      <LocaleProvider>
        <AuthProvider>
          <BrowserRouter>
            <AppRoutes />
          </BrowserRouter>
        </AuthProvider>
      </LocaleProvider>
    </QueryClientProvider>
  );
}
