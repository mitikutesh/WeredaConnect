import { useState } from "react";
import { Link } from "react-router";
import { Card } from "@/components/ui/Card";
import { Badge } from "@/components/ui/Badge";
import { useLocale } from "@/hooks/useLocale";
import { useListingReports, useReviewListingReports, type ListingReportStatus } from "@/hooks/useQuery";
import { formatDate, formatDateTime } from "@/lib/i18n";
import { isLite } from "@/lib/lite";
import { partyName } from "@/lib/user";

/* FUP-67 (listing-report-api.md 1.0.0): buyers' reports of crop listings and trips. Buyers see every
 * listing, so they report what no check catches (a phone number in a voice note or a photo, a scam).
 * The reports of one listing are decided together: dismissed (nothing wrong) or actioned (the admin
 * acted, for example suspended the owner on the user page). Reporter ids are for admins only.
 *
 * lite-mode.md section 5: the same queue also holds reports about a user (listingType "user", listingId is
 * the reported user's id). The server answers found=false for these and puts that id in ownerId, so such a
 * group is shown as a user report with a link to the user, not as a listing that no longer exists.
 *
 * lite-mode.md 1.1.3 section 5: in a Lite build an open crop or trip group also has "Take listing down",
 * which marks the reports actioned and takes the listing off the market in one call. */

interface ListingReport {
  listingId: string;
  listingType: string;
  ownerId: string;
  reporterId: string;
  reason: string;
  status: string;
  createdAt: string;
  reviewedAt?: string;
  reviewedBy?: string;
  reviewNote?: string;
}

interface ReportedListing {
  listingId: string;
  listingType: string;
  found: boolean;
  status?: string;
  ownerName?: string;
  cropType?: string;
  description?: string;
  audioNoteRef?: string;
  fromWoreda?: string;
  toWoreda?: string;
  departureDate?: string;
}

interface ListingGroup {
  listingId: string;
  listingType: string;
  ownerId: string;
  listing?: ReportedListing;
  reports: ListingReport[];
}

const NOTE_MAX = 500;
const USER_REPORT = "user";

const reasonVariant: Record<string, "danger" | "warning" | "default"> = {
  contact_info: "warning",
  scam: "danger",
  misleading: "warning",
  offensive: "danger",
  other: "default",
};

/* lite-mode.md 1.1.3 section 5: what an admin can still take off the market. A crop that is not
 * deleted, a trip that is open; the server decides in the end (a booked trip is refused). */
function canTakeDown(group: ListingGroup): boolean {
  const listing = group.listing;
  if (!listing || !listing.found) return false;
  if (group.listingType === "crop") return listing.status !== "deleted";
  return group.listingType === "trip" && listing.status === "open";
}

function fill(template: string, values: Record<string, string>): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => values[k] ?? "");
}

export function ListingReportsPage() {
  const { t, locale } = useLocale();
  const lite = isLite();
  const [tab, setTab] = useState<ListingReportStatus>("open");
  const { data, isLoading, isError, hasNextPage, fetchNextPage, isFetchingNextPage } = useListingReports(tab);
  const review = useReviewListingReports();
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [submitting, setSubmitting] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const pages = (data?.pages ?? []) as { reports?: ListingReport[]; listings?: ReportedListing[] }[];
  const listings = new Map<string, ReportedListing>();
  for (const page of pages) {
    for (const listing of page.listings ?? []) listings.set(`${listing.listingType}:${listing.listingId}`, listing);
  }

  // One group per listing, in the order the queue gives them; a retried page cannot double a report.
  const groups: ListingGroup[] = [];
  const byKey = new Map<string, ListingGroup>();
  const seen = new Set<string>();
  for (const page of pages) {
    for (const report of page.reports ?? []) {
      const reportKey = `${report.listingId}:${report.reporterId}`;
      if (seen.has(reportKey)) continue;
      seen.add(reportKey);
      const key = `${report.listingType}:${report.listingId}`;
      let group = byKey.get(key);
      if (!group) {
        group = {
          listingId: report.listingId,
          listingType: report.listingType,
          ownerId: report.ownerId,
          listing: listings.get(key),
          reports: [],
        };
        byKey.set(key, group);
        groups.push(group);
      }
      group.reports.push(report);
    }
  }

  function label(key: string, fallback: string): string {
    const text = t(key);
    return text === key ? fallback : text;
  }

  function changeTab(next: ListingReportStatus) {
    setTab(next);
    setNotice(null);
    setErrorMsg(null);
  }

  function decide(group: ListingGroup, decision: "dismissed" | "actioned", takeDown = false) {
    // A takedown cannot be undone by the admin or the owner, so it asks first.
    if (takeDown && !window.confirm(t("listingReports.takeDownConfirm"))) return;
    const note = (notes[group.listingId] ?? "").trim();
    setSubmitting(group.listingId);
    setNotice(null);
    setErrorMsg(null);
    review.mutate(
      { listingId: group.listingId, decision, note: note || undefined, takeDown: takeDown || undefined },
      {
        onSuccess: (result) => {
          const count = Number(result?.reviewed ?? 0);
          if (takeDown) {
            setNotice(
              fill(t(result?.takenDown ? "listingReports.takenDownNotice" : "listingReports.takeDownAlreadyGone"), {
                count: String(count),
              }),
            );
          } else {
            setNotice(
              count === 0
                ? t("listingReports.alreadyDecided")
                : fill(t(decision === "dismissed" ? "listingReports.dismissedNotice" : "listingReports.actionedNotice"), {
                    count: String(count),
                  }),
            );
          }
          setNotes((prev) => {
            const next = { ...prev };
            delete next[group.listingId];
            return next;
          });
        },
        onError: (err: unknown) => {
          const code = (err as { code?: string }).code;
          setErrorMsg(code ? label(`errors.${code}`, t("errors.actionFailed")) : t("errors.actionFailed"));
        },
        onSettled: () => setSubmitting(null),
      },
    );
  }

  function listingSummary(group: ListingGroup) {
    const listing = group.listing;
    if (group.listingType === USER_REPORT) return null;
    if (!listing || !listing.found) {
      return <p className="text-sm text-orange-ink">{t("listingReports.listingGone")}</p>;
    }
    return (
      <div className="space-y-1 text-sm">
        {group.listingType === "crop" ? (
          <p className="font-semibold">{listing.cropType ?? group.listingId}</p>
        ) : (
          <p className="font-semibold">
            {fill(t("listingReports.route"), { from: listing.fromWoreda ?? "", to: listing.toWoreda ?? "" })}
            {listing.departureDate && (
              <span className="ml-2 font-normal text-slate">
                {fill(t("listingReports.departs"), { date: formatDate(listing.departureDate) })}
              </span>
            )}
          </p>
        )}
        {listing.status && (
          <p className="text-slate">{fill(t("listingReports.listingStatus"), { status: listing.status })}</p>
        )}
        {listing.description && <p className="max-w-3xl whitespace-pre-line">{listing.description}</p>}
        {listing.audioNoteRef && (
          <p className="text-orange-ink">{fill(t("listingReports.audioNote"), { ref: listing.audioNoteRef })}</p>
        )}
      </div>
    );
  }

  const tabButton = (value: ListingReportStatus, text: string) => (
    <button
      type="button"
      aria-pressed={tab === value}
      onClick={() => changeTab(value)}
      className={`rounded-[10px] px-3 py-1 text-sm ${
        tab === value ? "bg-ink text-white" : "border border-field hover:bg-paper"
      }`}
    >
      {text}
    </button>
  );

  let body;
  if (isLoading) {
    body = (
      <Card>
        <div className="flex items-center justify-center py-12 text-slate">{t("common.loading")}</div>
      </Card>
    );
  } else if (groups.length === 0) {
    body = isError ? null : (
      <Card>
        <div className="flex items-center justify-center py-12 text-slate">
          {t(tab === "open" ? "listingReports.emptyOpen" : "listingReports.emptyDecided")}
        </div>
      </Card>
    );
  } else {
    body = groups.map((group) => {
      const busy = submitting === group.listingId;
      const isUserReport = group.listingType === USER_REPORT;
      // A user report: the reported user is the "owner". An older server may leave ownerId empty, then
      // listingId is that user's id.
      const ownerId = isUserReport ? group.ownerId || group.listingId : group.ownerId;
      const ownerLabel = partyName(group.listing?.ownerName, ownerId, locale);
      return (
        <section
          key={`${group.listingType}:${group.listingId}`}
          aria-label={`${t(`listingReports.${group.listingType}`)} ${group.listingId}`}
          className="mb-4"
        >
          <Card>
            <div className="mb-3 flex flex-wrap items-start justify-between gap-2">
              <div className="space-y-1">
                <div className="flex flex-wrap items-center gap-2">
                  <Badge variant="info">{label(`listingReports.${group.listingType}`, group.listingType)}</Badge>
                  {!isUserReport && <span className="text-xs text-slate">{group.listingId}</span>}
                  <Badge variant={group.reports.length > 1 ? "danger" : "warning"}>
                    {fill(t("listingReports.reportCount"), { count: String(group.reports.length) })}
                  </Badge>
                </div>
                <p className="text-sm">
                  {t(isUserReport ? "listingReports.reportedUser" : "listingReports.owner")}:{" "}
                  <Link to={`/users/${ownerId}`} className="font-medium text-ink underline decoration-field underline-offset-2 hover:decoration-ink">
                    {ownerLabel}
                  </Link>
                </p>
              </div>
            </div>
            {listingSummary(group)}
            <ul className="mt-3 divide-y divide-track border-t border-track text-sm">
              {group.reports.map((report) => (
                <li key={report.reporterId} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2">
                  <Badge variant={reasonVariant[report.reason] ?? "default"}>
                    {label(`listingReports.reason_${report.reason}`, report.reason)}
                  </Badge>
                  <span>
                    {t("listingReports.reporter")}:{" "}
                    <Link to={`/users/${report.reporterId}`} className="text-ink underline decoration-field underline-offset-2 hover:decoration-ink">
                      {report.reporterId}
                    </Link>
                  </span>
                  <span className="text-slate">{formatDateTime(report.createdAt)}</span>
                  {report.status !== "open" && (
                    <span className="text-slate">
                      {fill(t("listingReports.decided"), {
                        status: label(`listingReports.status_${report.status}`, report.status),
                        date: report.reviewedAt ? formatDateTime(report.reviewedAt) : "",
                      })}
                      {report.reviewNote ? `: ${report.reviewNote}` : ""}
                    </span>
                  )}
                </li>
              ))}
            </ul>
            {tab === "open" && (
              <div className="mt-3 flex flex-col gap-2 border-t border-track pt-3 md:flex-row md:items-start">
                <textarea
                  value={notes[group.listingId] ?? ""}
                  onChange={(e) => setNotes((prev) => ({ ...prev, [group.listingId]: e.target.value }))}
                  aria-label={t("listingReports.note")}
                  placeholder={t("listingReports.note")}
                  maxLength={NOTE_MAX}
                  rows={2}
                  className="w-full rounded-[10px] border border-field px-2 py-1 text-sm focus:border-ink focus:outline-none md:max-w-md"
                />
                <div className="flex flex-wrap gap-2">
                  <button
                    type="button"
                    onClick={() => decide(group, "dismissed")}
                    disabled={busy}
                    className="rounded-[10px] border border-field px-3 py-1 text-sm hover:bg-paper disabled:opacity-50"
                  >
                    {t("listingReports.dismiss")}
                  </button>
                  <button
                    type="button"
                    onClick={() => decide(group, "actioned")}
                    disabled={busy}
                    className="rounded-[10px] bg-ink px-3 py-1 text-sm text-white hover:opacity-90 disabled:opacity-50"
                  >
                    {t("listingReports.markActioned")}
                  </button>
                  {lite && canTakeDown(group) && (
                    <button
                      type="button"
                      onClick={() => decide(group, "actioned", true)}
                      disabled={busy}
                      className="rounded-[10px] border border-danger/40 px-3 py-1 text-sm text-danger hover:bg-danger-tint disabled:opacity-50"
                    >
                      {t("listingReports.takeDown")}
                    </button>
                  )}
                </div>
              </div>
            )}
          </Card>
        </section>
      );
    });
  }

  return (
    <div>
      <h2 className="text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("listingReports.title")}</h2>
      <p className="mb-4 mt-1 max-w-3xl text-sm text-slate">{t("listingReports.subtitle")}</p>
      <div className="mb-4 flex flex-wrap gap-2">
        {tabButton("open", t("listingReports.tab_open"))}
        {tabButton("dismissed", t("listingReports.tab_dismissed"))}
        {tabButton("actioned", t("listingReports.tab_actioned"))}
      </div>
      {errorMsg && (
        <div role="alert" className="mb-4 rounded-[10px] border border-danger/30 bg-danger-tint px-4 py-2 text-sm text-danger">
          {errorMsg}
        </div>
      )}
      {isError && (
        <div role="alert" className="mb-4 rounded-[10px] border border-danger/30 bg-danger-tint px-4 py-2 text-sm text-danger">
          {t("listingReports.loadFailed")}
        </div>
      )}
      {notice && (
        <div role="status" className="mb-4 rounded-[10px] border border-success/30 bg-success-tint px-4 py-2 text-sm text-success">
          {notice}
        </div>
      )}
      {body}
      {hasNextPage && (
        <div className="flex justify-center p-4">
          <button
            type="button"
            onClick={() => fetchNextPage()}
            disabled={isFetchingNextPage}
            className="rounded-[10px] border border-field px-3 py-1 text-sm hover:bg-paper disabled:opacity-50"
          >
            {t("listingReports.loadMore")}
          </button>
        </div>
      )}
    </div>
  );
}
