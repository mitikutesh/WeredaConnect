import type { ReactNode } from "react";
import { Badge } from "@/components/ui/Badge";
import { useLocale } from "@/hooks/useLocale";
import { formatDateTime } from "@/lib/i18n";
import { formatFix, formatKm, type CheckInEvidence } from "@/lib/pickup";

/* FUP-287, FUP-604: one stored check-in as the admin reads it, for the pickup kinds and for the drop-off check-in and
 * attempt: the server's receipt time, the phone's capture time, the fix and its accuracy, the distance to the point it
 * was measured against, whether it was measured and why not (late, out of range, a fix the phone flagged as a mock
 * location, FUP-445 a fix coarser than 1,000 m), and who sent it. */

/** One label and value; nothing for an empty value. */
export function Row({ label, children }: { label: string; children: ReactNode }) {
  if (children == null || children === "") return null;
  return (
    <div className="flex justify-between gap-3">
      <dt className="text-slate shrink-0">{label}</dt>
      <dd className="text-right">{children}</dd>
    </div>
  );
}

export function CheckInEvidenceDetails({
  entry,
  distanceLabel,
  outOfRangeText,
}: {
  entry: CheckInEvidence;
  distanceLabel: string;
  outOfRangeText: string;
}) {
  const { t } = useLocale();
  return (
    <dl className="space-y-2 text-xs">
      <Row label={t("pickup.receivedAt")}>{formatDateTime(entry.receivedAt)}</Row>
      <Row label={t("pickup.capturedAt")}>{entry.capturedAt ? formatDateTime(entry.capturedAt) : ""}</Row>
      <Row label={t("pickup.fix")}>{formatFix(entry) || t("pickup.noFix")}</Row>
      <Row label={distanceLabel}>{formatKm(entry.distanceKm)}</Row>
      <Row label={t("pickup.measured")}>
        <Badge variant={entry.distanceChecked ? "success" : "warning"}>
          {entry.distanceChecked ? t("pickup.measured") : t("pickup.notMeasured")}
        </Badge>
      </Row>
      <Row label={t("pickup.by")}>{entry.by ?? ""}</Row>
      {entry.late && <p className="text-orange-ink">{t("pickup.late")}</p>}
      {entry.outOfRange && <p className="text-orange-ink">{outOfRangeText}</p>}
      {entry.mocked && <p className="text-orange-ink">{t("pickup.mocked")}</p>}
      {entry.coarse && <p className="text-orange-ink">{t("pickup.coarse")}</p>}
    </dl>
  );
}
