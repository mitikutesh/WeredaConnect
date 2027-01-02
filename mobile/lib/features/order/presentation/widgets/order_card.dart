import 'package:flutter/material.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';
import 'package:wereda_connect/core/models/order_status_sets.dart';
import 'package:wereda_connect/core/models/payment.dart';
import 'package:wereda_connect/core/utils/date_locale.dart';
import 'package:wereda_connect/core/utils/ethiopia_time.dart';
import 'package:wereda_connect/core/utils/etb_format.dart';
import 'package:wereda_connect/core/utils/party_name.dart';
import 'package:wereda_connect/features/crop_listing/domain/models/crop_type.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/widgets/escrow_status_badge.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/status_chip.dart';

/// One order in a list, laid out like the order boards' summary: crop and
/// quantity as the title, the other party under it, the amount on the right
/// with the order day, then the status pill. A farmer's unanswered funded
/// order ends with Reject and Accept, the boards' two-button row.
///
/// The amount is the viewer's own (F-1): the buyer's total with the
/// transport line, the farmer's crop money as "You receive", the trucker's
/// transport pay. A farmer never sees the buyer's total next to Accept.
class OrderCard extends StatelessWidget {
  final Order order;
  final VoidCallback? onTap;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;
  final bool isFarmerView;

  /// The trucker of the order looks at it: the amount is the transport pay.
  final bool isTruckerView;

  /// The order's escrow is held for review (FRD-06): an "Under Review" chip,
  /// and no Accept, which the server refuses while it is held (Reject stays).
  final bool underReview;

  /// False while the list has not yet learned which orders are under
  /// review: Accept shows disabled until then.
  final bool acceptEnabled;

  /// False while an answer from a card runs: Reject and Accept both show
  /// disabled, so no second, opposite answer can be sent meanwhile.
  final bool actionsEnabled;

  /// The card the list leads with: raised on its soft shadow.
  final bool raised;

  const OrderCard({
    required this.order,
    super.key,
    this.onTap,
    this.onAccept,
    this.onReject,
    this.isFarmerView = false,
    this.isTruckerView = false,
    this.underReview = false,
    this.acceptEnabled = true,
    this.actionsEnabled = true,
    this.raised = false,
    this.lite,
  });

  /// Whether this is the Lite build (WC-281), where the card is a request:
  /// no money is paid through the app, so the amount is the estimated value
  /// for every viewer, and the farmer answers a `created` request. Null (the
  /// app) reads [Environment.lite]; tests set it.
  final bool? lite;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lite = this.lite ?? Environment.lite;
    final day = formatDate(dayInEthiopia(order.createdAt));
    // A legacy order without cropCost: the crop subtotal, never the total.
    // A trucker order without a transport cost shows no amount, not 0.
    final (double? value, String? amountLabel) = lite
        ? (order.quantity * order.pricePerUnit, l10n.liteEstimatedValue)
        : isFarmerView
            ? (
                farmerEscrowShare(
                  subtotal: order.quantity * order.pricePerUnit,
                  cropCost: order.cropCost,
                ),
                l10n.orderYouReceive,
              )
            : isTruckerView
                ? (order.transportCost, l10n.orderYourTransportPay)
                : (order.orderTotal ?? order.totalPrice, null);
    // SIM-33: an amount, a quantity or a name that cannot be real (a
    // negative total, 0 kg, an id for a name) reads as a dash.
    final amount = value == null ? null : etbAmountText(value, l10n);
    final party = partyDisplayName(
      isFarmerView ? order.buyerName : order.farmerName,
      l10n,
    );
    // Only the buyer pays the transport on top of the crops.
    final transport =
        lite || isFarmerView || isTruckerView ? null : order.transportCost;
    // Show accept/reject buttons only once the order is funded (buyer
    // has paid into escrow). This matches the order detail screen, the
    // repositories, and the server's funded→accepted transition: at
    // `created` the farmer can't act yet, so the action would no-op
    // (mobile) or be rejected by the server (web). ESC-15: a trip
    // order stays funded after the farmer's accept while the trucker
    // is asked, so the buttons go once the farmer answered.
    // Lite: a request is answered at `created`.
    final showActions = isFarmerView &&
        order.status == (lite ? OrderStatus.created : OrderStatus.funded) &&
        !isLiteLegacyOrder(order, lite: lite) &&
        farmerResponseOf(order) == CommitmentResponse.pending &&
        (onAccept != null || onReject != null);

    final quintals = quintalsInParensText(order.quantity, l10n);
    const muted = TextStyle(fontSize: 13, color: AppTheme.slate);

    return FwCard(
      raised: raised,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Kilograms lead; the quintals follow small and muted.
                    Text.rich(
                      TextSpan(
                        text: '${CropType.labelFor(order.cropType, l10n)} · '
                            '${kgQuantityText(order.quantity, l10n)}',
                        children: [
                          if (quintals.isNotEmpty)
                            TextSpan(
                              text: ' ${quintals.replaceAll(' ', '\u00A0')}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0,
                                color: AppTheme.slate,
                              ),
                            ),
                        ],
                      ),
                      style: FwText.cardTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${isFarmerView ? l10n.buyer : l10n.farmer}: '
                      '${party.isEmpty ? noValueMark : party}',
                      style: muted.copyWith(fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (amount != null) ...[
                    if (amountLabel != null) Text(amountLabel, style: muted),
                    // The viewer's money, in the role colour.
                    Text(
                      amount,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.17,
                        color: context.roleColors.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                  ],
                  Text(day, style: muted),
                ],
              ),
            ],
          ),
          if (transport != null && transport > 0) ...[
            const SizedBox(height: 6),
            Text(
              '${l10n.transportCost}: ${etbAmountText(transport, l10n)}',
              style: muted,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusChip(
                label: orderStatusLabel(
                  order.status,
                  l10n,
                  lite: lite,
                  farmerView: isFarmerView,
                  legacy: isLiteLegacyOrder(order, lite: lite),
                ),
                kind: orderStatusKind(order.status),
                icon: orderStatusIcon(order.status),
              ),
              if (underReview && !lite)
                const EscrowStatusBadge(status: PaymentStatus.held),
            ],
          ),
          if (showActions) ...[
            const SizedBox(height: 12),
            // The orange Accept with the outlined Reject before it.
            Row(
              children: [
                if (onReject != null)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: actionsEnabled ? onReject : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: Text(
                        lite ? l10n.truckerDeclineRequest : l10n.rejectOrder,
                      ),
                    ),
                  ),
                if (onAccept != null && !underReview) ...[
                  if (onReject != null) const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed:
                          acceptEnabled && actionsEnabled ? onAccept : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: Text(l10n.acceptOrder),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Maps order lifecycle states onto the shared six-kind status vocabulary.
StatusKind orderStatusKind(OrderStatus status) {
  return switch (status) {
    OrderStatus.created => StatusKind.neutral,
    OrderStatus.pendingPayment => StatusKind.warning,
    OrderStatus.paymentSubmitted => StatusKind.warning,
    OrderStatus.funded => StatusKind.info,
    OrderStatus.accepted => StatusKind.info,
    OrderStatus.rejected => StatusKind.error,
    OrderStatus.cancelled => StatusKind.neutral,
    OrderStatus.pickupConfirmed => StatusKind.transit,
    OrderStatus.inTransit => StatusKind.transit,
    OrderStatus.delivered => StatusKind.success,
    OrderStatus.disbursing => StatusKind.info,
    OrderStatus.settled => StatusKind.success,
    OrderStatus.paymentFailed => StatusKind.error,
    OrderStatus.disputed => StatusKind.error,
    OrderStatus.disputeResolved => StatusKind.neutral,
    OrderStatus.awaitingTransport => StatusKind.warning,
    OrderStatus.unknown => StatusKind.neutral,
  };
}

/// The chip icon of an order status whose kind's default glyph would not
/// tell it apart (BUG-L5): a new order and a cancelled one are both neutral
/// and shared the empty circle. Null keeps the kind's default.
IconData? orderStatusIcon(OrderStatus status) {
  return switch (status) {
    OrderStatus.created => Icons.receipt_long_outlined,
    OrderStatus.cancelled => Icons.block,
    _ => null,
  };
}

/// Localized display label for an order status, shared by the status chip
/// and the Home recent-activity feed.
///
/// Lite (WC-281): a new request waits for the farmer ([farmerView] picks the
/// wording) and a `settled` one reads "Completed". [lite] defaults to
/// [Environment.lite]. [legacy] marks an order of the full app
/// ([isLiteLegacyOrder]), which reads "Older order".
String orderStatusLabel(
  OrderStatus status,
  AppLocalizations l10n, {
  bool? lite,
  bool farmerView = false,
  bool legacy = false,
}) {
  if (lite ?? Environment.lite) {
    // An order of the full app that carries a payment mark
    // ([isLiteLegacyOrder]): no Lite wording, whatever its status.
    if (legacy) return l10n.liteOlderOrder;
    if (status == OrderStatus.created) {
      return farmerView
          ? l10n.liteRequestWaitingForYourAnswer
          : l10n.liteRequestWaitingForFarmer;
    }
    if (status == OrderStatus.settled) return l10n.liteRequestCompleted;
    // An order made in the full app has no Lite wording.
    if (isLiteLegacyOrderStatus(status, lite: true)) {
      return l10n.liteOlderOrder;
    }
  }
  return switch (status) {
    OrderStatus.created => l10n.statusCreated,
    OrderStatus.pendingPayment => l10n.statusPendingPayment,
    OrderStatus.paymentSubmitted => l10n.statusPaymentSubmitted,
    OrderStatus.funded => l10n.statusFunded,
    OrderStatus.accepted => l10n.orderAccepted,
    OrderStatus.rejected => l10n.orderRejected,
    OrderStatus.cancelled => l10n.orderCancelled,
    OrderStatus.pickupConfirmed => l10n.statusPickupConfirmed,
    OrderStatus.inTransit => l10n.statusInTransit,
    OrderStatus.delivered => l10n.statusDelivered,
    OrderStatus.disbursing => l10n.statusDisbursing,
    OrderStatus.settled => l10n.statusSettled,
    OrderStatus.paymentFailed => l10n.statusPaymentFailed,
    OrderStatus.disputed => l10n.statusDisputed,
    OrderStatus.disputeResolved => l10n.statusDisputeResolved,
    OrderStatus.awaitingTransport => l10n.statusAwaitingTransport,
    OrderStatus.unknown => l10n.orderStatusUpdating,
  };
}
