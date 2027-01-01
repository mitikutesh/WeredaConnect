import { useState } from "react";
import { useParams } from "react-router";
import { Card } from "@/components/ui/Card";
import { Badge } from "@/components/ui/Badge";
import { ReputationPanel } from "@/components/reputation/ReputationPanel";
import { useLocale } from "@/hooks/useLocale";
import { useOlderProfileHistory, useUserDetail, useUserAction } from "@/hooks/useQuery";
import { formatDate, formatDateTime } from "@/lib/i18n";
import { olderCursorOf, profileHistoryPageOf, type ProfileHistoryPage } from "@/lib/profileHistory";
import { isLite } from "@/lib/lite";
import { isDeletedUser, userName, userPhone } from "@/lib/user";

const FIELD_LABELS: Record<string, string> = {
  displayName: "users.name",
  woreda: "users.woreda",
  companyName: "users.companyName",
};

/**
 * FUP-317: the user's name, woreda and company name history from the profile edit audit rows, so a name changed
 * around a disputed order or a fraud case can be traced. Absent from the response: not configured or not read.
 * FUP-420: "Load older edits" reads the next 50 before the oldest one shown, until the first edit is reached.
 */
function ProfileHistory({
  userId,
  first,
  deleted,
  t,
}: {
  userId: string;
  first: ProfileHistoryPage | null;
  deleted: boolean;
  t: (key: string) => string;
}) {
  const [started, setStarted] = useState(false);
  const cursor = deleted ? null : olderCursorOf(first);
  const older = useOlderProfileHistory(userId, cursor, started);
  const history = first ? [...first.edits, ...(older.data?.pages.flatMap((page) => page.edits) ?? [])] : undefined;
  // Before the first click the first page decides; after it, the last page read (a failed read keeps the button).
  const moreToLoad = cursor != null && (!started || !older.data || older.hasNextPage);
  const busy = started && older.isFetching;

  function loadOlder() {
    if (!started) setStarted(true);
    else if (!older.data) void older.refetch();
    else void older.fetchNextPage();
  }

  let body;
  if (deleted) {
    body = <p className="text-sm text-slate">{t("users.profileHistoryDeleted")}</p>;
  } else if (!history) {
    body = <p className="text-sm text-slate">{t("users.profileHistoryUnavailable")}</p>;
  } else if (history.length === 0) {
    body = <p className="text-sm text-slate">{t("users.profileHistoryEmpty")}</p>;
  } else {
    body = (
      <ol className="space-y-3" aria-label={t("users.profileHistory")}>
        {history.map((edit, i) => {
          const changes = Array.isArray(edit.changes) ? edit.changes : [];
          return (
            <li key={`${edit.editedAt}-${i}`} className="border-b border-track pb-3 last:border-0 last:pb-0">
              <div className="text-xs text-slate">{edit.editedAt ? formatDateTime(edit.editedAt) : ""}</div>
              {changes.length === 0 ? (
                <p className="mt-1 text-sm text-slate">{t("users.profileHistoryNoDetail")}</p>
              ) : (
                <dl className="mt-1 space-y-1 text-sm">
                  {changes.map((change) => (
                    <div key={change.field} className="flex flex-wrap gap-x-2">
                      <dt className="text-slate">
                        {FIELD_LABELS[change.field] ? t(FIELD_LABELS[change.field]) : change.field}
                      </dt>
                      <dd>
                        <span>{change.from || t("users.profileHistoryNone")}</span>
                        <span> → </span>
                        <span className="font-medium">{change.to || t("users.profileHistoryNone")}</span>
                      </dd>
                    </div>
                  ))}
                </dl>
              )}
            </li>
          );
        })}
      </ol>
    );
  }

  return (
    <Card>
      <h3 className="mb-4 text-[15px] font-extrabold">{t("users.profileHistory")}</h3>
      {body}
      {started && older.isError && (
        <p role="alert" className="mt-3 text-sm text-danger">
          {t("users.profileHistoryOlderFailed")}
        </p>
      )}
      {moreToLoad && (
        <div className="mt-3 flex justify-center">
          <button
            type="button"
            onClick={loadOlder}
            disabled={busy}
            className="rounded-[10px] border border-field px-3 py-1 text-sm hover:bg-paper disabled:opacity-50"
          >
            {busy ? t("common.loading") : t("users.profileHistoryLoadOlder")}
          </button>
        </div>
      )}
    </Card>
  );
}

export function UserDetailPage() {
  const { id } = useParams<{ id: string }>();
  const { t, locale } = useLocale();
  const { data, isLoading } = useUserDetail(id || "");
  const userAction = useUserAction();
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  // WC-281 (Lite): the action whose copy onto the user's listings failed, offered again in the warning.
  const [listingsLeftAction, setListingsLeftAction] = useState<string | null>(null);
  const [listingsHidden, setListingsHidden] = useState(false);
  const lite = isLite();

  const resp = data as Record<string, unknown> | undefined;
  const user = (resp?.user as Record<string, unknown>) || {};
  // FRD-07: admin-only, next to the user in the response; fraud_confirmed is the Fraud Review reject.
  const suspendReason = typeof resp?.suspendReason === "string" ? resp.suspendReason : "";
  // FUP-317: newest first, at most 50; absent when the server could not read it or withheld it. The server says
  // profileHistoryHidden for a deleting or deleted account (the phone is still set while the deletion runs).
  const profileHistory = profileHistoryPageOf(resp);
  const profileHistoryHidden =
    resp?.profileHistoryHidden === true || isDeletedUser(resp?.user as Record<string, unknown> | undefined);

  if (isLoading) {
    return <div className="text-slate">{t("common.loading")}</div>;
  }

  // hideAgain: a suspend sent for a user who is already suspended, to write their listings again.
  function handleAction(action: string, hideAgain = false) {
    if (!id) return;
    setErrorMsg(null);
    setListingsLeftAction(null);
    setListingsHidden(false);
    userAction.mutate(
      { id, action: { action } },
      {
        onSuccess: (res: unknown) => {
          // The server flags a suspend or unsuspend that stands while the listings did not follow.
          if ((res as { listingsLeft?: boolean } | null | undefined)?.listingsLeft === true) {
            setListingsLeftAction(action);
          } else if (hideAgain) {
            setListingsHidden(true);
          }
        },
        onError: (err: unknown) => {
          const code = (err as { code?: string }).code;
          const key = code ? `errors.${code}` : "errors.actionFailed";
          const msg = t(key);
          setErrorMsg(msg !== key ? msg : t("errors.actionFailed"));
        },
      },
    );
  }

  return (
    <div>
      <h2 className="mb-6 text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("users.detail")}</h2>
      {errorMsg && (
        <div className="mb-4 rounded-[10px] border border-danger/30 bg-danger-tint px-4 py-2 text-sm text-danger">
          {errorMsg}
        </div>
      )}
      {listingsLeftAction && (
        <div
          role="alert"
          className="mb-4 flex flex-wrap items-center justify-between gap-3 rounded-[10px] border border-orange/60 bg-orange-tint px-4 py-2 text-sm text-orange-ink"
        >
          <span>{t("users.listingsLeft")}</span>
          <button
            type="button"
            onClick={() => handleAction(listingsLeftAction, listingsLeftAction === "suspend")}
            className="rounded-[10px] border border-orange/60 px-3 py-1 text-sm"
          >
            {t("users.listingsRetry")}
          </button>
        </div>
      )}
      {listingsHidden && (
        <div role="status" className="mb-4 rounded-[10px] border border-field px-4 py-2 text-sm">
          {t("users.listingsHidden")}
        </div>
      )}
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <Card>
          <dl className="space-y-3">
            <div className="flex justify-between">
              <dt className="text-slate">{t("users.name")}</dt>
              <dd className="font-medium">{userName(user, locale)}</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-slate">{t("users.phone")}</dt>
              <dd>{userPhone(user, locale)}</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-slate">{t("users.role")}</dt>
              <dd><Badge>{String(user.role || "")}</Badge></dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-slate">{t("users.woreda")}</dt>
              <dd>{String(user.woreda || "")}</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-slate">{t("users.joined")}</dt>
              <dd>{user.createdAt ? formatDate(String(user.createdAt)) : ""}</dd>
            </div>
            {Boolean(user.suspended) && suspendReason && (
              <div className="flex justify-between gap-4">
                <dt className="text-slate">{t("users.suspendReason")}</dt>
                <dd className="text-right">
                  {suspendReason === "fraud_confirmed" ? t("users.suspendReason_fraud_confirmed") : suspendReason}
                </dd>
              </div>
            )}
          </dl>

          <div className="mt-6 flex flex-wrap gap-2">
            <button
              onClick={() => handleAction(user.suspended ? "unsuspend" : "suspend")}
              className={`rounded-[10px] px-3 py-1.5 text-sm text-white ${user.suspended ? "bg-success" : "bg-danger"}`}
            >
              {user.suspended ? t("users.activate") : t("users.suspend")}
            </button>
            {/* WC-281: in Lite a suspension hides the user's listings. A user suspended before that, or whose
                listings could not be written, is suspended again here: the account stays suspended. */}
            {lite && Boolean(user.suspended) && (
              <button
                type="button"
                onClick={() => handleAction("suspend", true)}
                className="rounded-[10px] border border-field px-3 py-1.5 text-sm hover:bg-paper"
              >
                {t("users.hideListingsAgain")}
              </button>
            )}
            {/* Verify sets faydaVerified. Lite has no Fayda (lite-mode.md), so the button is left out. */}
            {!lite && (
              <button
                onClick={() => handleAction("verify")}
                className="rounded-[10px] bg-ink px-3 py-1.5 text-sm text-white"
              >
                {t("users.verify")}
              </button>
            )}
          </div>
        </Card>

        {!lite && (
          <Card>
            <h3 className="mb-4 text-[15px] font-extrabold">{t("users.transactionHistory")}</h3>
            <p className="text-sm text-slate">{t("common.noData")}</p>
          </Card>
        )}

        <div className="lg:col-span-2">
          <ProfileHistory userId={id || ""} first={profileHistory} deleted={profileHistoryHidden} t={t} />
        </div>

        {/* ESC-32: points, tier, tags, restrictions and events, with the admin actions. */}
        {id && (
          <div className="lg:col-span-2">
            <ReputationPanel userId={id} />
          </div>
        )}
      </div>
    </div>
  );
}
