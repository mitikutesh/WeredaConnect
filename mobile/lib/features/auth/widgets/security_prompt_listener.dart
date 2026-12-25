import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/widgets/kyc_required_dialog.dart';
import 'package:wereda_connect/features/auth/widgets/step_up_dialog.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/escrow_error_l10n.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// Sends a KYC-rejected payment again after the buyer verified.
typedef KycPaymentResubmitter = Future<void> Function(
  BuildContext context,
  KycRequired event,
);

/// Shows the prompts that background work cannot resolve on its own:
///
/// - [StepUpRequired]: a queued payment, dispute or drop-out hit AUTH_040
///   (password) or AUTH_041 (Fayda login, for higher-risk payments; a
///   password step may follow). The prompt names which ([StepUpKind]).
///   After the user confirms,
///   [SecurityEvents.stepUpCompleted] fires and the sync workers retry the
///   still-pending operations.
/// - [KycRequired]: a queued payment hit ORDER_KYC_REQUIRED (the local order
///   was already reverted). Once the buyer verifies with Fayda as this
///   account's owner, the same payment is queued again via
///   [SecurityPromptListener.resubmitPayment]; a failed or cancelled
///   verification leaves it unsent.
/// - [SyncOperationRejected]: the server refused a queued change for good
///   (a refused order change, and a crop listing or trip change refused by
///   an ESC-12 part B code, was already put back); a snackbar says why.
///   It never waits for, or closes, an open prompt. Refusals that arrive
///   together (one sync batch) share snackbars: one per distinct message.
///   Another user's refusal (shared device) is not shown.
///
/// Sits around the authenticated shell. Only one prompt shows at a time and
/// repeats of the same kind while it is open are dropped. Cancelling the
/// step-up prompt quiets it for [SecurityEvents.stepUpCooldown].
class SecurityPromptListener extends StatefulWidget {
  final Widget child;
  final SecurityEvents? events;

  /// Defaults to the app-wide OrderBloc's repository (no bloc state change,
  /// so an open list screen is not disturbed). Tests inject one.
  final KycPaymentResubmitter? resubmitPayment;

  /// Replaces the Fayda screen the KYC and Fayda step-up prompts open (tests).
  final WidgetBuilder? verificationScreen;

  const SecurityPromptListener({
    required this.child,
    this.events,
    this.resubmitPayment,
    this.verificationScreen,
    super.key,
  });

  static Future<void> _resubmitViaOrderRepository(
    BuildContext context,
    KycRequired event,
  ) =>
      context.read<OrderBloc>().repository.submitPayment(
            event.orderId,
            event.paymentReference,
            paymentMethod: event.paymentMethod!,
          );

  @override
  State<SecurityPromptListener> createState() => _SecurityPromptListenerState();
}

class _SecurityPromptListenerState extends State<SecurityPromptListener> {
  /// How long refusals are gathered before they are shown, so a refused
  /// batch reads as one message instead of a queue of identical snackbars.
  static const _rejectionBurst = Duration(milliseconds: 300);

  StreamSubscription<SecurityEvent>? _sub;
  bool _showing = false;
  final List<String> _rejectionTexts = [];
  Timer? _rejectionTimer;

  SecurityEvents get _events => widget.events ?? SecurityEvents.instance;

  @override
  void initState() {
    super.initState();
    _sub = _events.events.listen(_onEvent);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _rejectionTimer?.cancel();
    super.dispose();
  }

  Future<void> _onEvent(SecurityEvent event) async {
    if (event is SyncOperationRejected) {
      _explainRejection(event);
      return;
    }
    if (_showing || !mounted) return;
    if (context.read<AuthBloc>().state is! AuthAuthenticated) return;
    // Lite (WC-281) has no Fayda and no payment: a KYC prompt or a Fayda
    // step-up has nothing to open. The password step-up (AUTH_040) stays.
    if (Environment.lite &&
        (event is KycRequired ||
            (event is StepUpRequired && event.withFayda))) {
      return;
    }
    _showing = true;
    try {
      switch (event) {
        case StepUpRequired(:final withFayda, :final kind):
          final outcome =
              await _confirmStepUp(withFayda: withFayda, kind: kind);
          // Cancelled: stay quiet for a while instead of reopening on every
          // background sync. A Fayda attempt that did not finish is not a
          // "no": the next sync asks again.
          if (outcome == StepUpOutcome.declined) _events.stepUpDeclined();
          if (outcome == StepUpOutcome.verified && mounted) {
            final l10n = AppLocalizations.of(context)!;
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(
                  kind == StepUpKind.payment
                      ? l10n.stepUpDone
                      : l10n.stepUpDoneRetrying,
                ),
              ),
            );
          }
        case KycRequired():
          final verified = await showKycRequiredDialog(
            context,
            reason: event.reason,
            verificationScreen: widget.verificationScreen,
          );
          if (verified && mounted) await _resubmit(event);
        case SyncOperationRejected():
          // Shown by _explainRejection without the one-prompt gate.
          break;
      }
    } finally {
      _showing = false;
    }
  }

  void _explainRejection(SyncOperationRejected event) {
    if (!mounted) return;
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return;
    if (event.userId != null && event.userId != auth.userId) return;
    final text = _rejectionText(event, AppLocalizations.of(context)!);
    if (!_rejectionTexts.contains(text)) _rejectionTexts.add(text);
    _rejectionTimer ??= Timer(_rejectionBurst, _showRejections);
  }

  /// The fraud checks keep the wording the listing form uses; everything
  /// else goes through [syncRejectionErrorCode].
  String _rejectionText(SyncOperationRejected event, AppLocalizations l10n) {
    final message = event.message;
    // A refused trip create has the same code and its own sentence (below).
    if (message.startsWith('FRAUD_DUPLICATE_LISTING') &&
        event.entityType != 'trip') {
      return l10n.fraudDuplicateListing;
    }
    if (message.startsWith('FRAUD_VELOCITY_EXCEEDED')) {
      // The server's listing limit resets at the next UTC hour.
      return l10n.fraudVelocityExceeded(60 - DateTime.now().toUtc().minute);
    }
    if (event.entityType == paymentIntentEntityType &&
        !isFraudAccountHeldMessage(message)) {
      // A queued delivery payment that failed for good (FUP-70): the
      // message is an escrow error code, shown with the escrow texts.
      return localizeEscrowError(l10n, message.split(':').first.trim(), '');
    }
    return localizeErrorCode(
      syncRejectionErrorCode(
        entityType: event.entityType,
        action: event.action,
        message: message,
        // FUP-336: a check-in's kind picks its texts.
        entityId: event.entityId,
      ),
      l10n,
      // ESC-31: a reputation refusal names the day the restriction ends.
      message: message,
    );
  }

  void _showRejections() {
    _rejectionTimer = null;
    final texts = List.of(_rejectionTexts);
    _rejectionTexts.clear();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    for (final text in texts) {
      messenger?.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  /// The password prompt, or for a higher-risk payment (AUTH_041) the Fayda login.
  /// The password prompt only closes unconfirmed when cancelled. Both name
  /// what waits for them ([kind], FUP-181).
  Future<StepUpOutcome> _confirmStepUp({
    required bool withFayda,
    required StepUpKind kind,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    if (withFayda) {
      return showFaydaStepUpDialog(
        context,
        securityEvents: _events,
        verificationScreen: widget.verificationScreen,
        message: switch (kind) {
          StepUpKind.payment => l10n.faydaStepUpMessage,
          StepUpKind.dispute => l10n.faydaStepUpDisputeMessage,
          StepUpKind.other => l10n.faydaStepUpOtherMessage,
        },
      );
    }
    final ok = await showStepUpDialog(
      context,
      securityEvents: _events,
      message: switch (kind) {
        StepUpKind.payment => l10n.stepUpRequiredMessage,
        StepUpKind.dispute => l10n.stepUpDisputeMessage,
        StepUpKind.other => l10n.stepUpOtherMessage,
      },
    );
    return ok ? StepUpOutcome.verified : StepUpOutcome.declined;
  }

  Future<void> _resubmit(KycRequired event) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!event.canResubmit) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.kycVerifiedPayAgain)),
      );
      return;
    }
    try {
      await (widget.resubmitPayment ??
          SecurityPromptListener._resubmitViaOrderRepository)(context, event);
      // An open order checkout reads the order again (ESC-44).
      _events.paymentResubmitted(event.orderId);
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.kycPaymentResubmitted)),
      );
    } on Object catch (e) {
      debugPrint('[SecurityPromptListener] payment resubmit failed: $e');
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.kycVerifiedPayAgain)),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
