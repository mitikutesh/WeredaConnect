import { Card } from "@/components/ui/Card";
import { useLocale } from "@/hooks/useLocale";
import { formatDateTime } from "@/lib/i18n";
import type { CheckInEvidence, DropoffEvidence } from "@/lib/pickup";
import { fill } from "@/lib/trail";
import { CheckInEvidenceDetails, Row } from "./CheckInEvidence";
import { ExtendDropoff } from "./ExtendDropoff";

/* FUP-604 (delivery-verification-api.md 2.27.0 P.4): the trucker's drop-off check-in and, when one was kept, the first
 * attempt more than 5 km from every drop-off point, with what the parties' view leaves out: the fix, the sender and
 * whether the check-in was not measured because the phone flagged the fix as a mock location or, FUP-445
 * (2.29.0), because the fix was coarser than 1,000 m (such a check-in never lets the system confirm the delivery,
 * so a silent buyer becomes a dispute). On the transaction view and the dispute's Timeline tab.
 * FUP-339 (2.31.0): the drop-off deadline as stored now (transaction view), the one extension of it once made, and,
 * while the server says the order can be extended and the page passed the order, the extend action. */
export function DropoffEvidenceCard({
  evidence,
  orderId,
  version,
}: {
  evidence: DropoffEvidence;
  /** With `version`, the extend action is offered when the evidence says `extendable`. */
  orderId?: string;
  version?: number;
}) {
  const { t } = useLocale();
  const extension = evidence.extension;
  const sections: { key: string; title: string; entry: CheckInEvidence | undefined }[] = [
    { key: "checkIn", title: t("dropoff.kind_checkIn"), entry: evidence.checkIn },
  ];
  if (evidence.attempt) sections.push({ key: "attempt", title: t("dropoff.kind_attempt"), entry: evidence.attempt });

  return (
    <Card>
      <h3 className="mb-4 text-[15px] font-extrabold">{t("dropoff.title")}</h3>
      {(evidence.deadlineAt || extension) && (
        <dl className="mb-4 space-y-3 text-sm">
          <Row label={t("dropoff.deadline")}>{evidence.deadlineAt ? formatDateTime(evidence.deadlineAt) : ""}</Row>
          {extension ? (
            <Row label={t("dropoff.extension")}>
              {fill(t("dropoff.extensionValue"), {
                hours: extension.hours,
                from: extension.fromDeadlineAt ? formatDateTime(extension.fromDeadlineAt) : "",
                to: extension.toDeadlineAt ? formatDateTime(extension.toDeadlineAt) : "",
              })}
              {extension.at ? ` (${formatDateTime(extension.at)})` : ""}
            </Row>
          ) : null}
        </dl>
      )}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        {sections.map(({ key, title, entry }) => (
          <section key={key} aria-label={title} className="rounded-[10px] border border-line p-3">
            <h4 className="mb-2 text-sm font-medium">{title}</h4>
            {entry ? (
              <CheckInEvidenceDetails
                entry={entry}
                distanceLabel={t("dropoff.distance")}
                outOfRangeText={t("dropoff.outOfRange")}
              />
            ) : (
              <p className="text-xs text-slate">{t("pickup.noCheckIn")}</p>
            )}
          </section>
        ))}
      </div>
      {evidence.extendable && orderId ? (
        <ExtendDropoff orderId={orderId} version={version ?? 0} maxHours={evidence.extensionMaxHours} />
      ) : null}
    </Card>
  );
}
