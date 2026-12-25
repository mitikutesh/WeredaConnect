import { Wallet, TrendingUp, Scale, ShieldAlert, Lock, Users, Sprout, Truck, ShoppingBasket, Inbox, ListChecks } from "lucide-react";
import { KpiCard } from "@/components/ui/Card";
import { useLocale } from "@/hooks/useLocale";
import { useDashboardStats } from "@/hooks/useQuery";
import { formatETB } from "@/lib/i18n";
import { isLite } from "@/lib/lite";

export function DashboardPage() {
  const { t, locale } = useLocale();
  const { data, isLoading } = useDashboardStats();

  const stats = (data as Record<string, number>) || {};

  if (isLoading) {
    return <div className="text-slate">{t("common.loading")}</div>;
  }

  // Lite (lite-mode.md): no escrow, commission or dispute numbers. The same stats call already counts
  // the people, the requests (orders without money) and the active listings.
  if (isLite()) {
    return (
      <div>
        <h2 className="mb-6 text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("dashboard.title")}</h2>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <KpiCard label={t("dashboard.totalUsers")} value={stats.totalUsers ?? 0} icon={<Users size={20} />} />
          <KpiCard label={t("dashboard.farmers")} value={stats.totalFarmers ?? 0} icon={<Sprout size={20} />} />
          <KpiCard label={t("dashboard.truckers")} value={stats.totalTruckers ?? 0} icon={<Truck size={20} />} />
          <KpiCard label={t("dashboard.buyers")} value={stats.totalBuyers ?? 0} icon={<ShoppingBasket size={20} />} />
          <KpiCard
            label={t("dashboard.activeListings")}
            value={stats.activeListings ?? 0}
            icon={<ListChecks size={20} />}
          />
          <KpiCard label={t("dashboard.requests")} value={stats.totalOrders ?? 0} icon={<Inbox size={20} />} />
          <KpiCard
            label={t("dashboard.fraudFlags")}
            value={stats.fraudSignalsCount ?? 0}
            icon={<ShieldAlert size={20} />}
          />
        </div>
      </div>
    );
  }

  return (
    <div>
      <h2 className="mb-6 text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("dashboard.title")}</h2>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <KpiCard
          label={t("dashboard.activeEscrows")}
          value={stats.activeEscrows ?? 0}
          icon={<Wallet size={20} />}
        />
        <KpiCard
          label={t("dashboard.totalRevenue")}
          value={formatETB(stats.totalCommissions ?? 0, locale)}
          icon={<TrendingUp size={20} />}
        />
        <KpiCard
          label={t("dashboard.openDisputes")}
          value={stats.disputedEscrows ?? 0}
          icon={<Scale size={20} />}
        />
        {/* FRD-07: the signals waiting for review, and the escrows held for it (the held queue). */}
        <KpiCard
          label={t("dashboard.fraudFlags")}
          value={stats.fraudSignalsCount ?? 0}
          icon={<ShieldAlert size={20} />}
        />
        <KpiCard
          label={t("dashboard.heldEscrows")}
          value={stats.heldEscrows ?? 0}
          icon={<Lock size={20} />}
        />
      </div>
    </div>
  );
}
