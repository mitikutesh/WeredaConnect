import { useEffect, useState } from "react";
import { useNavigate } from "react-router";
import { Card } from "@/components/ui/Card";
import { DataTable } from "@/components/ui/DataTable";
import { Badge } from "@/components/ui/Badge";
import { SearchInput } from "@/components/ui/SearchInput";
import { useLocale } from "@/hooks/useLocale";
import { useUsers } from "@/hooks/useQuery";
import { formatDate } from "@/lib/i18n";
import { userName, userPhone } from "@/lib/user";

const roleVariant: Record<string, "success" | "info" | "warning" | "danger"> = {
  farmer: "success",
  trucker: "info",
  buyer: "warning",
  admin: "danger",
};

/** How long the search box waits after the last keystroke before the list is read. */
const SEARCH_DELAY_MS = 300;

export function UsersPage() {
  const { t, locale } = useLocale();
  const [search, setSearch] = useState("");
  // The search is sent once the admin pauses: each new search text can cost the server several table reads.
  const [query, setQuery] = useState("");
  useEffect(() => {
    const timer = setTimeout(() => setQuery(search.trim()), SEARCH_DELAY_MS);
    return () => clearTimeout(timer);
  }, [search]);
  const navigate = useNavigate();
  const { data, isLoading, isError, hasNextPage, fetchNextPage, isFetchingNextPage } = useUsers(
    query || undefined,
  );

  // Every page loaded so far; a retried page cannot show a user twice.
  const users: Record<string, unknown>[] = [];
  const seen = new Set<string>();
  for (const page of (data?.pages ?? []) as { users?: Record<string, unknown>[] }[]) {
    for (const user of page.users ?? []) {
      const id = String(user.userId ?? "");
      if (seen.has(id)) continue;
      seen.add(id);
      users.push(user);
    }
  }

  const columns = [
    {
      key: "displayName",
      header: t("users.name"),
      render: (row: Record<string, unknown>) => userName(row, locale),
    },
    {
      key: "phoneNumber",
      header: t("users.phone"),
      render: (row: Record<string, unknown>) => userPhone(row, locale),
    },
    {
      key: "role",
      header: t("users.role"),
      render: (row: Record<string, unknown>) => {
        const role = String(row.role || "");
        return (
          <Badge variant={roleVariant[role] || "default"}>
            {t(`users.${role}`) || role}
          </Badge>
        );
      },
    },
    { key: "woreda", header: t("users.woreda") },
    {
      key: "status",
      header: t("users.status"),
      render: (row: Record<string, unknown>) => (
        <Badge variant={row.suspended ? "danger" : "success"}>
          {row.suspended ? t("users.suspended") : t("users.active")}
        </Badge>
      ),
    },
    {
      key: "createdAt",
      header: t("users.joined"),
      render: (row: Record<string, unknown>) =>
        row.createdAt ? formatDate(String(row.createdAt)) : "",
    },
  ];

  return (
    <div>
      <h2 className="mb-6 text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("users.title")}</h2>
      <Card>
        <div className="mb-4 max-w-full md:max-w-sm">
          <SearchInput value={search} onChange={setSearch} />
        </div>
        {isError && (
          <div role="alert" className="mb-4 rounded-[10px] border border-danger/30 bg-danger-tint px-4 py-2 text-sm text-danger">
            {t("users.loadFailed")}
          </div>
        )}
        {/* The server read part of the table and found no match there: more users remain to search. */}
        {!isLoading && users.length === 0 && hasNextPage ? (
          <p role="status" className="py-8 text-center text-sm text-slate">
            {t("users.searchMore")}
          </p>
        ) : (
          <DataTable
            columns={columns}
            data={users}
            isLoading={isLoading}
            onRowClick={(row) => navigate(`/users/${row.userId}`)}
          />
        )}
        {hasNextPage && (
          <div className="flex justify-center p-4">
            <button
              type="button"
              onClick={() => fetchNextPage()}
              disabled={isFetchingNextPage}
              className="rounded-[10px] border border-field px-3 py-1 text-sm hover:bg-paper disabled:opacity-50"
            >
              {isFetchingNextPage ? t("common.loading") : t("users.loadMore")}
            </button>
          </div>
        )}
      </Card>
    </div>
  );
}
