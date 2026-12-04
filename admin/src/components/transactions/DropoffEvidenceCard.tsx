import { Card } from "@/components/ui/Card";
import { useLocale } from "@/hooks/useLocale";
import type { CheckInEvidence, DropoffEvidence } from "@/lib/pickup";
import { CheckInEvidenceDetails } from "./CheckInEvidence";

/* FUP-604 (delivery-verification-api.md 2.27.0 P.4): the trucker's drop-off check-in and, when one was kept, the first
 * attempt more than 5 km from every drop-off point, with what the parties' view leaves out: the fix, the sender and
 * whether the check-in was not measured because the phone flagged the fix as a mock location or, FUP-445
 * (2.29.0), because the fix was coarser than 1,000 m (such a check-in never lets the system confirm the delivery,
 * so a silent buyer becomes a dispute). On the transaction view and the dispute's Timeline tab. */
export function DropoffEvidenceCard({ evidence }: { evidence: DropoffEvidence }) {
  const { t } = useLocale();
  const sections: { key: string; title: string; entry: CheckInEvidence | undefined }[] = [
    { key: "checkIn", title: t("dropoff.kind_checkIn"), entry: evidence.checkIn },
  ];
  if (evidence.attempt) sections.push({ key: "attempt", title: t("dropoff.kind_attempt"), entry: evidence.attempt });

  return (
    <Card>
      <h3 className="mb-4 text-[15px] font-extrabold">{t("dropoff.title")}</h3>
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
    </Card>
  );
}
