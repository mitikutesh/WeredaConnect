import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/models/order_pricing.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/utils/etb_format.dart';
import 'package:wereda_connect/features/auth/widgets/step_up_dialog.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_bloc.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_event.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_state.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/escrow_error_l10n.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/screens/escrow_status_screen.dart';
import 'package:wereda_connect/features/order/presentation/widgets/payment_cards.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/navigation/pop_if_current.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';
import 'package:wereda_connect/features/order/presentation/commission_label.dart';

/// Buyer payment initiation screen with commission breakdown (a sibling of
/// the Buyer · Telebirr payment board: the amount in the green card, the
/// breakdown card, the escrow and Fayda notes, Confirm pinned at the foot).
///
/// Supports both online (immediate) and offline (queued intent) flows.
class InitiatePaymentScreen extends StatelessWidget {
  final String deliveryId;
  final String buyerId;
  final String farmerId;
  final String farmerName;
  final double amount;

  /// The split of the order this delivery fulfils (its `cropCost`,
  /// `transportCost` and `commissionAmount`). The server pays the escrow out
  /// exactly so (escrow-protocol.md rule 6 and Commission Calculation).
  final double? orderCropCost;
  final double? orderTransportCost;
  final double? orderCommission;

  /// The order's own commission rate, for the row's label.
  final double? orderCommissionRate;

  /// Replaces the Fayda screen the Fayda step-up opens (tests).
  final WidgetBuilder? faydaVerificationScreen;

  const InitiatePaymentScreen({
    required this.deliveryId,
    required this.buyerId,
    required this.farmerId,
    required this.farmerName,
    required this.amount,
    this.orderCropCost,
    this.orderTransportCost,
    this.orderCommission,
    this.orderCommissionRate,
    this.faydaVerificationScreen,
    super.key,
  });

  bool get _hasOrderSplit =>
      orderCropCost != null ||
      orderTransportCost != null ||
      orderCommission != null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // SIM-30: the server's split. With the order's split (the pay button only
    // opens this screen for a delivery whose order it found), the commission
    // is the order's, charged on top of the crop cost. Only without one does
    // the server fall back to the legacy 2.5 % (5 ETB minimum) taken out of
    // the amount.
    final legacyCommission = roundEtb(max(amount * 0.025, 5.0));
    final commission = _hasOrderSplit
        ? roundEtb(orderCommission ?? legacyCommission)
        : legacyCommission;
    final truckerPayout =
        _hasOrderSplit ? roundEtb(orderTransportCost ?? 0) : 0.0;
    final farmerPayout =
        _hasOrderSplit ? roundEtb(orderCropCost ?? 0) : amount - commission;
    final shortId =
        deliveryId.length > 8 ? deliveryId.substring(0, 8) : deliveryId;

    return BlocListener<EscrowBloc, EscrowState>(
      listener: (context, state) {
        if (state is PaymentInitiated) {
          final toPayUrl = state.toPayUrl;
          if (toPayUrl != null && toPayUrl.isNotEmpty) {
            // Async (real Telebirr) gateway: hand off to the status screen,
            // which opens the Telebirr H5 checkout and polls GET /escrow/{id}
            // until the webhook flips it to `escrowed`.
            pushReplacementIfCurrent(
              context,
              MaterialPageRoute<void>(
                builder: (_) => EscrowStatusScreen(
                  escrowId: state.payment.paymentId,
                  awaitingPayment: true,
                  toPayUrl: toPayUrl,
                ),
              ),
            );
          } else {
            // Mock/sync gateway: funds already held (`escrowed`).
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.escrowPaymentSuccess),
              ),
            );
            pushReplacementIfCurrent(
              context,
              MaterialPageRoute<void>(
                builder: (_) => EscrowStatusScreen(
                  escrowId: state.payment.paymentId,
                ),
              ),
            );
          }
        } else if (state is PaymentQueued) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.escrowPaymentQueued),
            ),
          );
          popIfCurrent(context);
        } else if (state is EscrowError && state.code == stepUpRequiredCode) {
          // Payment with an old session: confirm the password, then send the
          // same payment again.
          _retryAfterStepUp(context);
        } else if (state is EscrowError &&
            state.code == faydaStepUpRequiredCode) {
          // Above 10,000 ETB: a fresh Fayda login instead of the password.
          _retryAfterFaydaStepUp(context);
        } else if (state is EscrowError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                localizeEscrowError(
                  AppLocalizations.of(context)!,
                  state.code,
                  state.message,
                ),
              ),
              backgroundColor: AppTheme.statusError,
            ),
          );
        }
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            child: FwContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FwDetailHeader(title: l10n.escrowPayForDelivery),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The amount, with who is paid for which delivery.
                        PaymentAmountCard(
                          amount: amount,
                          detail: '${l10n.escrowPaymentTo(farmerName)} · '
                              '${l10n.escrowDeliveryNumber(shortId)}',
                        ),
                        const SizedBox(height: 14),

                        // Amount breakdown card
                        FwCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FwMoneyRow(
                                label: l10n.escrowTotalAmount,
                                amount: l10n.etbCurrency(
                                  formatEtbAmount(amount),
                                ),
                              ),
                              const SizedBox(height: 9),
                              FwMoneyRow(
                                // A rate of the crop cost, not of this
                                // amount, so the order's label has none.
                                label: _hasOrderSplit
                                    ? commissionLabelFor(
                                        l10n,
                                        orderCommissionRate,
                                      )
                                    : l10n.escrowCommission(
                                        (commission / amount * 100)
                                            .toStringAsFixed(1),
                                      ),
                                amount: l10n.etbCurrency(
                                  formatEtbAmount(commission),
                                ),
                              ),
                              const SizedBox(height: 9),
                              FwMoneyRow(
                                label: l10n.escrowFarmerReceives,
                                amount: l10n.etbCurrency(
                                  formatEtbAmount(farmerPayout),
                                ),
                                total: true,
                              ),
                              if (truckerPayout > 0) ...[
                                const SizedBox(height: 9),
                                FwMoneyRow(
                                  label: l10n.escrowTruckerReceives,
                                  amount: l10n.etbCurrency(
                                    formatEtbAmount(truckerPayout),
                                  ),
                                  total: true,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Escrow protection info
                        FwNoteBox(
                          icon: Icons.shield,
                          child: Text(l10n.escrowProtectionInfo),
                        ),

                        // Fayda ID warning (advisory, server enforces)
                        if (amount > 10000) ...[
                          const SizedBox(height: 12),
                          FwNoteBox.cream(
                            icon: Icons.warning_amber,
                            child: Text(l10n.escrowFaydaWarning),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Confirm, pinned at the foot (54 tall, a large touch target).
        bottomNavigationBar: BlocBuilder<EscrowBloc, EscrowState>(
          builder: (context, state) {
            final isLoading = state is EscrowLoading;
            return FwBottomActions(
              children: [
                FilledButton.icon(
                  onPressed:
                      isLoading ? null : () => _showConfirmation(context),
                  icon: isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppTheme.ink,
                            ),
                          ),
                        )
                      : const Icon(Icons.check),
                  // The page's one orange action (the theme's button).
                  label: Text(l10n.escrowConfirmPayment),
                ),
                FwActionNote(l10n.escrowFundsHeldInfo),
              ],
            );
          },
        ),
      ),
    );
  }

  InitiatePayment get _paymentEvent => InitiatePayment(
        deliveryId: deliveryId,
        buyerId: buyerId,
        farmerId: farmerId,
        amount: amount,
      );

  Future<void> _retryAfterStepUp(BuildContext context) async {
    final ok = await showStepUpDialog(context);
    if (ok && context.mounted) {
      context.read<EscrowBloc>().add(_paymentEvent);
    }
  }

  Future<void> _retryAfterFaydaStepUp(BuildContext context) async {
    final outcome = await showFaydaStepUpDialog(
      context,
      verificationScreen: faydaVerificationScreen,
    );
    if (outcome == StepUpOutcome.verified && context.mounted) {
      context.read<EscrowBloc>().add(_paymentEvent);
    }
  }

  void _showConfirmation(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final dl10n = AppLocalizations.of(context)!;
        return AlertDialog(
          title: Text(dl10n.escrowConfirmPayment),
          content: Text(
            dl10n.escrowConfirmPaymentDialog(
              formatEtbAmount(amount),
              farmerName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(dl10n.cancel),
            ),
            FilledButton(
              // Beside Cancel, not stacked under it: the theme's button is
              // full width.
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                context.read<EscrowBloc>().add(_paymentEvent);
              },
              child: Text(dl10n.escrowPayButton),
            ),
          ],
        );
      },
    );
  }
}
