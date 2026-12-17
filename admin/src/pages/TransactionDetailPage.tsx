import { useParams, useNavigate } from "react-router";
import type { ReactNode } from "react";
import { ArrowLeft } from "lucide-react";
import { Card } from "@/components/ui/Card";
import { Badge } from "@/components/ui/Badge";
import { LedgerCard, RecordedSplitRow, TruckerLegRows } from "@/components/escrows/MoneyLegs";
import { CancelDelivery } from "@/components/transactions/CancelDelivery";
import { ChangeCommission } from "@/components/transactions/ChangeCommission";
import { HandoffPhoto, TransactionTimeline } from "@/components/transactions/TransactionTimeline";
import { PickupEvidenceCard } from "@/components/transactions/PickupEvidenceCard";
import { DropoffEvidenceCard } from "@/components/transactions/DropoffEvidenceCard";
import { ConductCard } from "@/components/transactions/ConductCard";
import { useLocale } from "@/hooks/useLocale";
import { useTransactionDetail } from "@/hooks/useQuery";
import { formatETB, formatDateTime } from "@/lib/i18n";
import {
  orderStatusVariant,
  stageVariant,
  escrowStatusVariant,
  deliveryStatusVariant,
  orderStatusLabel,
  stageLabel,
  escrowStatusLabel,
  deliveryStatusLabel,
  adminQueueLabel,
  commitmentResponseLabel,
  transportFailureLabel,
  partyLabel,
  deriveStage,
  formatGps,
} from "@/lib/transaction";
import { fill } from "@/lib/trail";
import { partyName } from "@/lib/user";
import { formatRatePercent, isCommissionEditable } from "@/lib/commission";
import type { DropoffEvidence, PickupEvidence } from "@/lib/pickup";
import type { TransactionConduct } from "@/lib/conduct";

type Row = Record<string, unknown>;

function s(v: unknown): string {
  return v == null ? "" : String(v);
}

/** A label/value row inside a detail card; hidden entirely when value is empty. */
function Field({ label, children }: { label: string; children: ReactNode }) {
  if (children == null || children === "") return null;
  return (
    <div className="flex justify-between gap-3">
      <dt className="text-slate shrink-0">{label}</dt>
      <dd className="text-right">{children}</dd>
    </div>
  );
}

export function TransactionDetailPage() {
  const { orderId } = useParams<{ orderId: string }>();
  const { t, locale } = useLocale();
  const navigate = useNavigate();
  const { data, isLoading } = useTransactionDetail(orderId || "");

  if (isLoading) {
    return <div className="text-slate">{t("common.loading")}</div>;
  }

  const resp = (data as Row) || {};
  const order = (resp.order as Row) || {};
  const escrow = resp.escrow as Row | null;
  const delivery = resp.delivery as Row | null;
  const timeline = (resp.timeline as Row[]) || [];
  // FUP-287: the pickup judgement with its check-ins, admin only; absent for an order never judged by check-ins.
  const pickupEvidence = resp.pickupEvidence as PickupEvidence | undefined;
  // FUP-604: the trucker's drop-off check-in and attempt as stored, admin only; {} for an order the drop-off
  // judgement covers with neither stored ("No check-in"), absent for an order it never covered.
  const dropoffEvidence = resp.dropoffEvidence as DropoffEvidence | undefined;
  // GCR-07: each party's conduct stamp; absent when the server has no reputation table configured.
  const conduct = resp.conduct as TransactionConduct | undefined;

  const status = s(order.status);
  const stage = deriveStage(status);

  const gps = formatGps;

  return (
    <div>
      <button
        onClick={() => navigate("/transactions")}
        className="mb-4 inline-flex items-center gap-1 text-sm text-slate hover:text-ink"
      >
        <ArrowLeft size={16} /> {t("common.back")}
      </button>

      <div className="mb-6 flex flex-wrap items-center gap-3">
        <h2 className="text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("transactions.detail")}</h2>
        <span className="font-mono text-xs text-slate">{s(order.orderId)}</span>
        <Badge variant={stageVariant[stage] || "default"}>{stageLabel(stage, t)}</Badge>
        <Badge variant={orderStatusVariant[status] || "default"}>
          {orderStatusLabel(status, t)}
        </Badge>
      </div>

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        {/* Parties */}
        <Card>
          <h3 className="mb-4 text-[15px] font-extrabold">{t("transactions.parties")}</h3>
          <dl className="space-y-3 text-sm">
            <Field label={t("transactions.buyer")}>
              {partyName(order.buyerName, order.buyerId, locale)}
            </Field>
            <Field label={t("transactions.buyerPhone")}>{s(delivery?.buyerPhone)}</Field>
            <Field label={t("transactions.seller")}>
              {partyName(order.farmerName, order.farmerId, locale)}
            </Field>
            <Field label={t("transactions.sellerPhone")}>{s(delivery?.farmerPhone)}</Field>
            <Field label={t("transactions.trucker")}>
              {partyName(order.truckerName, order.truckerId, locale) || t("transactions.noTrucker")}
            </Field>
            <Field label={t("transactions.truckerPhone")}>{s(delivery?.truckerPhone)}</Field>
            <Field label={t("transactions.crop")}>{s(order.cropType)}</Field>
            <Field label={t("transactions.quantity")}>
              {order.quantity != null ? `${Number(order.quantity)} kg` : ""}
            </Field>
            <Field label={t("transactions.createdAt")}>
              {order.createdAt ? formatDateTime(s(order.createdAt)) : ""}
            </Field>
            {/* ESC-06: after it, the buyer may cancel an accepted order nobody picked up. */}
            {order.pickupDeadlineAt ? (
              <Field label={t("transactions.pickupDeadline")}>
                {formatDateTime(s(order.pickupDeadlineAt))}
              </Field>
            ) : null}
            {/* ESC-06: the order waits in the admin stuck-order queue. */}
            {order.adminQueueReason ? (
              <Field label={t("transactions.adminQueue")}>
                <Badge variant="warning">{adminQueueLabel(s(order.adminQueueReason), t)}</Badge>{" "}
                {order.adminQueuedAt ? formatDateTime(s(order.adminQueuedAt)) : ""}
              </Field>
            ) : null}
            {/* ESC-15: the farmer is asked first, then the trucker; the deadlines the cron enforces. */}
            {order.farmerResponse ? (
              <Field label={t("transactions.farmerResponse")}>
                {commitmentResponseLabel(s(order.farmerResponse), t)}
              </Field>
            ) : null}
            {order.farmerDeadlineAt ? (
              <Field label={t("transactions.farmerDeadline")}>
                {formatDateTime(s(order.farmerDeadlineAt))}
              </Field>
            ) : null}
            {order.truckerResponse ? (
              <Field label={t("transactions.truckerResponse")}>
                {commitmentResponseLabel(s(order.truckerResponse), t)}
              </Field>
            ) : null}
            {order.truckerDeadlineAt ? (
              <Field label={t("transactions.truckerDeadline")}>
                {formatDateTime(s(order.truckerDeadlineAt))}
              </Field>
            ) : null}
            {order.transportFailure ? (
              <Field label={t("transactions.transportFailureLabel")}>
                <Badge variant="warning">{transportFailureLabel(s(order.transportFailure), t)}</Badge>
              </Field>
            ) : null}
            {order.buyerChoiceDeadlineAt ? (
              <Field label={t("transactions.buyerChoiceDeadline")}>
                {formatDateTime(s(order.buyerChoiceDeadlineAt))}
              </Field>
            ) : null}
            {order.cancelledBy ? (
              <Field label={t("transactions.cancelledBy")}>{partyLabel(s(order.cancelledBy), t)}</Field>
            ) : null}
            {/* Order-lifecycle 2.36.0: what the cancel cost the buyer, and who gets which part. */}
            {order.cancelFeeTotal != null ? (
              <Field label={t("transactions.cancelFee")}>
                {t("transactions.cancelFeeSplit")
                  .replace("{total}", formatETB(Number(order.cancelFeeTotal) || 0, locale))
                  .replace("{farmer}", formatETB(Number(order.cancelFeeFarmer) || 0, locale))
                  .replace("{trucker}", formatETB(Number(order.cancelFeeTrucker) || 0, locale))
                  .replace("{platform}", formatETB(Number(order.cancelFeePlatform) || 0, locale))}
              </Field>
            ) : null}
          </dl>
        </Card>

        {/* Payment & Escrow */}
        <Card>
          <h3 className="mb-4 text-[15px] font-extrabold">{t("transactions.payment")}</h3>
          {escrow ? (
            <dl className="space-y-3 text-sm">
              <Field label={t("transactions.escrowStatus")}>
                <Badge variant={escrowStatusVariant[s(escrow.status)] || "default"}>
                  {escrowStatusLabel(s(escrow.status), t)}
                </Badge>
              </Field>
              <Field label={t("transactions.amount")}>
                {formatETB(Number(escrow.amount) || 0, locale)}
              </Field>
              <Field label={t("transactions.commission")}>
                {formatETB(Number(escrow.commission) || 0, locale)}
              </Field>
              <Field label={t("transactions.farmerPayout")}>
                {formatETB(Number(escrow.farmerPayout) || 0, locale)}
              </Field>
              {escrow.truckerPayout != null && (
                <Field label={t("transactions.truckerPayout")}>
                  {formatETB(Number(escrow.truckerPayout) || 0, locale)}
                </Field>
              )}
              {/* ESC-24: where the transport leg stands, and a recorded per-leg verdict. */}
              <TruckerLegRows escrow={{ ...escrow, truckerId: undefined, truckerName: undefined }} showPayout={false} />
              <RecordedSplitRow escrow={escrow} />
              <Field label={t("transactions.paymentMethod")}>{s(order.paymentMethod)}</Field>
              <Field label={t("transactions.cbeRef")}>{s(order.cbeTransactionId)}</Field>
              <Field label={t("transactions.telebirrRef")}>{s(escrow.telebirrRef)}</Field>
              {escrow.releaseNotBefore != null && (
                <Field label={t("transactions.releaseNotBefore")}>
                  {formatDateTime(s(escrow.releaseNotBefore))}
                </Field>
              )}
              <Field label={t("transactions.releasedAt")}>
                {escrow.releasedAt ? formatDateTime(s(escrow.releasedAt)) : ""}
              </Field>
              <Field label={t("transactions.refundedAt")}>
                {escrow.refundedAt ? formatDateTime(s(escrow.refundedAt)) : ""}
              </Field>
              <Field label={t("transactions.completedAt")}>
                {escrow.completedAt ? formatDateTime(s(escrow.completedAt)) : ""}
              </Field>
            </dl>
          ) : (
            <div className="space-y-3 text-sm">
              <Field label={t("transactions.paymentMethod")}>{s(order.paymentMethod)}</Field>
              <Field label={t("transactions.cbeRef")}>{s(order.cbeTransactionId)}</Field>
              <Field label={t("transactions.commissionRate")}>
                {order.commissionRate != null ? formatRatePercent(Number(order.commissionRate)) : ""}
              </Field>
              <Field label={t("transactions.commission")}>
                {order.commissionAmount != null ? formatETB(Number(order.commissionAmount) || 0, locale) : ""}
              </Field>
              <Field label={t("transactions.orderTotal")}>
                {formatETB(Number(order.orderTotal) || 0, locale)}
              </Field>
              <p className="text-slate">{t("transactions.noEscrow")}</p>
              {/* The negotiated commission: an admin may agree another rate while the order is unpaid. */}
              {isCommissionEditable(status) && (
                <ChangeCommission
                  orderId={s(order.orderId)}
                  version={Number(order.version) || 0}
                  cropCost={Number(order.cropCost) || 0}
                  transportCost={Number(order.transportCost) || 0}
                  commissionRate={order.commissionRate != null ? Number(order.commissionRate) : null}
                  commissionAmount={Number(order.commissionAmount) || 0}
                  orderTotal={Number(order.orderTotal) || 0}
                />
              )}
            </div>
          )}
        </Card>

        {/* ESC-24: the ledger of an escrow on the ledger (ESC-20); nothing for the legacy model. */}
        {escrow && <LedgerCard escrow={escrow} />}

        {/* Delivery */}
        <Card>
          <h3 className="mb-4 text-[15px] font-extrabold">{t("transactions.delivery")}</h3>
          {delivery ? (
            <dl className="space-y-3 text-sm">
              <Field label={t("transactions.deliveryStatus")}>
                <Badge variant={deliveryStatusVariant[s(delivery.status)] || "default"}>
                  {deliveryStatusLabel(s(delivery.status), t)}
                </Badge>
              </Field>
              <Field label={t("transactions.pickupLocation")}>{gps(delivery.gpsPickup)}</Field>
              <Field label={t("transactions.pickedUpAt")}>
                {delivery.pickedUpAt ? formatDateTime(s(delivery.pickedUpAt)) : ""}
              </Field>
              <Field label={t("transactions.dropoffLocation")}>{gps(delivery.gpsDropoff)}</Field>
              <Field label={t("transactions.confirmedAt")}>
                {delivery.confirmedAt ? formatDateTime(s(delivery.confirmedAt)) : ""}
              </Field>
              {(["pickup", "dropoff", "arrival"] as const)
                // ESC-36: the trucker's arrival photo at the drop-off, shown only when the delivery has one.
                .filter((leg) => leg !== "arrival" || s(delivery.arrivalPhotoUrl) !== "")
                .map((leg) => {
                const url = s(delivery[`${leg}PhotoUrl`]);
                const label = t(`transactions.${leg}Photo`);
                return (
                  <Field key={leg} label={label}>
                    {url ? (
                      <HandoffPhoto url={url} label={label} openLabel={fill(t("transactions.openPhoto"), { label })} />
                    ) : (
                      ""
                    )}
                  </Field>
                );
              })}
            </dl>
          ) : (
            <p className="text-sm text-slate">{t("transactions.noDelivery")}</p>
          )}
          {/* FUP-19: a delivery picked up and never delivered is cancelled here once its money is decided. */}
          {delivery && (
            <div className="mt-4">
              <CancelDelivery
                deliveryId={s(delivery.deliveryId)}
                status={s(delivery.status)}
                version={Number(delivery.version) || 0}
                escrowStatus={escrow ? s(escrow.status) : null}
              />
            </div>
          )}
        </Card>

        {pickupEvidence && (
          <PickupEvidenceCard orderId={s(order.orderId)} version={Number(order.version) || 0} evidence={pickupEvidence} />
        )}

        {dropoffEvidence && (
          <DropoffEvidenceCard
            evidence={dropoffEvidence}
            orderId={s(order.orderId)}
            version={Number(order.version) || 0}
          />
        )}

        {conduct && <ConductCard conduct={conduct} />}

        {/* Timeline */}
        <Card>
          <h3 className="mb-4 text-[15px] font-extrabold">{t("transactions.timeline")}</h3>
          <TransactionTimeline timeline={timeline} />
        </Card>
      </div>
    </div>
  );
}
