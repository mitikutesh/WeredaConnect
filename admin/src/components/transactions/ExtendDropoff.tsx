import { useId, useState } from "react";
import { useLocale } from "@/hooks/useLocale";
import { useExtendDropoff } from "@/hooks/useQuery";
import { formatDateTime } from "@/lib/i18n";
import { extensionHours, isValidExtensionReason } from "@/lib/pickup";
import { fill } from "@/lib/trail";

/* FUP-339 (delivery-verification-api.md 2.31.0 P.4): extend the drop-off deadline (T8) once, after the trucker
 * reported a breakdown. Three steps, as the pickup re-open: the action, a form (how many hours, what the trucker
 * reported), then a confirm before anything is sent. The page offers it only while the server says the order can be
 * extended (`extendable`); the server decides again and refuses a second extension. No money moves. */

type Step = "closed" | "form" | "confirm";

export function ExtendDropoff({
  orderId,
  version,
  maxHours,
}: {
  orderId: string;
  /** The order version the page read; the server refuses the extension when the order moved since. */
  version: number;
  /** The most hours one extension adds (the server's bound). */
  maxHours: number | undefined;
}) {
  const { t } = useLocale();
  const extend = useExtendDropoff();
  const id = useId();
  const options = extensionHours(maxHours);
  const [step, setStep] = useState<Step>("closed");
  const [hours, setHours] = useState<number>(options.includes(24) ? 24 : (options[0] ?? 0));
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const busy = extend.isPending;

  function errorText(err: unknown): string {
    const { code } = err as { code?: string };
    if (code) {
      const message = t(`errors.${code}`);
      if (message !== `errors.${code}`) return message;
    }
    return t("errors.actionFailed");
  }

  function close() {
    setStep("closed");
    setReason("");
  }

  function submit() {
    setError(null);
    extend.mutate(
      { orderId, reason: reason.trim(), expectedVersion: version, hours },
      {
        onSuccess: (result) => {
          if (result?.alreadyApplied) setNotice(t("dropoffExtend.already"));
          else if (result?.dropoffDeadlineAt)
            setNotice(fill(t("dropoffExtend.done"), { deadline: formatDateTime(result.dropoffDeadlineAt) }));
          else setNotice(t("dropoffExtend.doneShort"));
          close();
        },
        onError: (err: unknown) => {
          setError(errorText(err));
          setStep("form");
        },
      },
    );
  }

  if (options.length === 0) return null;

  if (step === "closed") {
    return (
      <div className="mt-3 space-y-1">
        {notice && (
          <p role="status" className="text-xs text-success">
            {notice}
          </p>
        )}
        <button
          type="button"
          onClick={() => {
            setNotice(null);
            setError(null);
            setStep("form");
          }}
          className="rounded-[10px] border border-field px-2 py-1 text-xs hover:bg-paper"
        >
          {t("dropoffExtend.action")}
        </button>
      </div>
    );
  }

  if (step === "confirm") {
    return (
      <div className="mt-3 max-w-md space-y-2 rounded-[10px] border border-orange/60 bg-orange-wash p-2 text-left text-xs">
        <p className="text-sm font-medium">{fill(t("dropoffExtend.confirmQuestion"), { hours })}</p>
        <p className="text-slate">
          {t("dropoffExtend.reason")}: {reason.trim()}
        </p>
        <p className="text-slate">{t("dropoffExtend.once")}</p>
        {/* The buyer's not-delivered report opens at T8, so it moves with the extension (escrow-protocol 2.41.0). */}
        <p className="text-slate">{t("dropoffExtend.buyerWaits")}</p>
        <div className="flex gap-2">
          <button
            type="button"
            onClick={submit}
            disabled={busy}
            className="rounded-[10px] bg-ink px-2 py-1 text-white hover:opacity-90 disabled:opacity-50"
          >
            {t("dropoffExtend.confirm")}
          </button>
          <button
            type="button"
            onClick={() => setStep("form")}
            disabled={busy}
            className="rounded-[10px] border border-field px-2 py-1 hover:bg-paper disabled:opacity-50"
          >
            {t("dropoffExtend.back")}
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="mt-3 max-w-md space-y-2 rounded-[10px] border border-line p-2 text-left text-xs">
      <p className="font-medium">{t("dropoffExtend.title")}</p>
      <p className="text-slate">{t("dropoffExtend.hint")}</p>
      {error && (
        <p role="alert" className="text-danger">
          {error}
        </p>
      )}
      <div className="space-y-1">
        <label htmlFor={`${id}-hours`} className="block font-medium">
          {t("dropoffExtend.hours")}
        </label>
        <select
          id={`${id}-hours`}
          value={hours}
          onChange={(e) => setHours(Number(e.target.value))}
          className="rounded-[10px] border border-field px-2 py-1 text-sm focus:border-ink focus:outline-none"
        >
          {options.map((h) => (
            <option key={h} value={h}>
              {fill(t("dropoffExtend.hoursOption"), { hours: h })}
            </option>
          ))}
        </select>
      </div>
      <div className="space-y-1">
        <label htmlFor={`${id}-reason`} className="block font-medium">
          {t("dropoffExtend.reason")}
        </label>
        <textarea
          id={`${id}-reason`}
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          rows={3}
          maxLength={500}
          aria-describedby={`${id}-reason-hint`}
          className="w-full rounded-[10px] border border-field px-2 py-1 text-sm focus:border-ink focus:outline-none"
        />
        <p id={`${id}-reason-hint`} className="text-slate">
          {t("dropoffExtend.reasonHint")}
        </p>
      </div>
      <div className="flex gap-2">
        <button
          type="button"
          onClick={() => {
            setError(null);
            setStep("confirm");
          }}
          disabled={!isValidExtensionReason(reason)}
          className="rounded-[10px] bg-ink px-2 py-1 text-white hover:opacity-90 disabled:opacity-50"
        >
          {t("dropoffExtend.review")}
        </button>
        <button
          type="button"
          onClick={() => {
            setError(null);
            close();
          }}
          className="rounded-[10px] border border-field px-2 py-1 hover:bg-paper"
        >
          {t("dropoffExtend.cancel")}
        </button>
      </div>
    </div>
  );
}
