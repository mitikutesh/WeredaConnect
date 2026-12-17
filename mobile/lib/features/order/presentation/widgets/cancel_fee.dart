import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:wereda_connect/core/models/buyer_cancel_fee.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/utils/etb_format.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';

/// The fee's [rate] as the texts say it: 0.01 is "1%".
String cancelFeePercent(double rate) =>
    '${NumberFormat('0.##', 'en_US').format(rate * 100)}%';

/// The terms of the buyer's cancel fee, before the buyer pays
/// (order-lifecycle.md 2.36.0). [rate] is the order's own; an order [byTruck]
/// also has a last time to cancel.
class CancelFeeTermsNote extends StatelessWidget {
  const CancelFeeTermsNote({
    required this.rate,
    required this.byTruck,
    super.key,
  });

  final double rate;
  final bool byTruck;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final terms = l10n.cancelFeeTerms(cancelFeePercent(rate));
    return FwNoteBox.cream(
      key: const Key('cancel_fee_terms'),
      icon: Icons.info_outline,
      child: Text(byTruck ? '$terms ${l10n.cancelFeeTruckLimit}' : terms),
    );
  }
}

/// How often this buyer cancelled or did not collect a paid order lately
/// (order-lifecycle.md 2.36.0), beside the farmer's or the trucker's answer.
class BuyerRecentCancelsNote extends StatelessWidget {
  const BuyerRecentCancelsNote({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    return FwNoteBox.cream(
      key: const Key('order_buyer_recent_cancels'),
      icon: Icons.info_outline,
      child: Text(AppLocalizations.of(context)!.buyerRecentCancels(count)),
    );
  }
}

/// What the buyer loses by cancelling [order] now: the total, who gets which
/// part, what comes back, and when not to cancel at all.
class CancelFeeWarning extends StatelessWidget {
  const CancelFeeWarning({required this.order, required this.fee, super.key});

  /// The edges of the dialog around it: the amounts need the width on a small
  /// phone with large text.
  static const dialogInsets =
      EdgeInsets.symmetric(horizontal: 16, vertical: 24);

  final Order order;
  final BuyerCancelFee fee;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    String etb(double amount) => l10n.etbCurrency(formatEtbAmount(amount));
    final paid = order.orderTotal ?? order.totalPrice;
    final refund = etb(fee.refundOf(paid));
    return Column(
      key: const Key('cancel_fee_warning'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.cancelFeeWarning(etb(fee.total), etb(paid), refund),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        FwMoneyRow(label: l10n.cancelFeeToFarmer, amount: etb(fee.farmer)),
        if (fee.trucker > 0) ...[
          const SizedBox(height: 8),
          FwMoneyRow(label: l10n.cancelFeeToTrucker, amount: etb(fee.trucker)),
        ],
        const SizedBox(height: 8),
        FwMoneyRow(label: l10n.cancelFeeToPlatform, amount: etb(fee.platform)),
        const SizedBox(height: 8),
        FwMoneyRow(
          label: l10n.cancelFeeYouGetBack,
          amount: refund,
          total: true,
        ),
        const SizedBox(height: 12),
        Text(l10n.cancelFeeProblemHint),
      ],
    );
  }
}
