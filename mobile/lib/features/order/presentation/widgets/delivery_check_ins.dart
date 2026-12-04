import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/delivery.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/order_sync_follow.dart';
import 'package:wereda_connect/features/order/presentation/widgets/dropoff_check_in_card.dart';
import 'package:wereda_connect/features/order/presentation/widgets/pickup_check_in_card.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// FUP-327, FUP-371: the check-ins of a delivery's order on the delivery
/// detail, where the parties already are. Before pickup the arrival
/// check-ins ([PickupCheckInCard]: the trucker's "I have arrived", the
/// self-pickup buyer's, the farmer's "Crops are ready"); after it the
/// drop-off check-in ([DropoffCheckInCard]: the trucker's "Arrived at
/// drop-off", for the buyer by when to confirm). The same cards, rules and
/// repository calls as the order detail, through an order bloc of its own
/// over the app's order repository, so the shared list bloc is never
/// driven. The order is read from the repository (the phone's copy with the
/// signed-in user's queued check-ins, or the server on web), read again
/// after a check-in, and on the phone after each sync while a check-in made
/// here waits for the server's copy. Nothing shows without the order or on
/// an order the server did not stamp for the judgement.
class DeliveryCheckIns extends StatelessWidget {
  final Delivery delivery;
  final String userId;

  /// Around the card when one shows; nothing takes room otherwise.
  final EdgeInsetsGeometry padding;

  /// Where a check-in's GPS fix comes from; the device's GPS when null.
  final GpsCaptureService? gpsService;

  /// Takes the trucker's arrival photo at the drop-off; the camera when
  /// null.
  final ArrivalPhotoTaker? takeArrivalPhoto;

  /// The time now (UTC); the device clock when null. Tests move it.
  final DateTime Function()? clock;

  const DeliveryCheckIns({
    required this.delivery,
    required this.userId,
    this.padding = EdgeInsets.zero,
    this.gpsService,
    this.takeArrivalPhoto,
    this.clock,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final orderId = delivery.orderId;
    if (orderId == null || orderId.isEmpty) return const SizedBox.shrink();
    final BaseOrderRepository repository;
    try {
      repository = context.read<OrderBloc>().repository;
    } on Object {
      // No order side above this screen: nothing shows.
      return const SizedBox.shrink();
    }
    return BlocProvider<OrderBloc>(
      create: (_) => OrderBloc(repository: repository),
      child: _DeliveryCheckInsBody(config: this, orderId: orderId),
    );
  }
}

class _DeliveryCheckInsBody extends StatefulWidget {
  final DeliveryCheckIns config;
  final String orderId;

  const _DeliveryCheckInsBody({required this.config, required this.orderId});

  @override
  State<_DeliveryCheckInsBody> createState() => _DeliveryCheckInsBodyState();
}

class _DeliveryCheckInsBodyState extends State<_DeliveryCheckInsBody>
    with OrderSyncFollow<_DeliveryCheckInsBody> {
  /// The order last read. A reload or an action keeps it on screen.
  Order? _shown;

  DeliveryCheckIns get _config => widget.config;

  String get _orderId => widget.orderId;

  @override
  String get followedOrderId => _orderId;

  @override
  Order? get shownOrder => _shown;

  @override
  void initState() {
    super.initState();
    context.read<OrderBloc>().add(LoadOrderById(orderId: _orderId));
    // As on the order detail (FUP-285, FUP-411).
    followSyncResults();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OrderBloc, OrderState>(
      listener: (context, state) {
        if (state is CheckInSaved) {
          showCheckInSaved(context, state);
          context.read<OrderBloc>().add(LoadOrderById(orderId: _orderId));
        } else if (state is OrderError && _shown != null) {
          // A check-in refused or not saved. A first read that fails shows
          // nothing, as before the order is known.
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                localizeErrorCode(state.code, l10n, message: state.message),
              ),
            ),
          );
        }
      },
      builder: (context, state) {
        if (state is SingleOrderLoaded && state.order.orderId == _orderId) {
          _shown = state.order;
        }
        final order = _shown;
        if (order == null) return const SizedBox.shrink();
        final delivery = _config.delivery;
        final busy = state is OrderLoading;
        final Widget card;
        if (delivery.status == DeliveryStatus.pending) {
          if (!PickupCheckInCard.showsFor(order)) {
            return const SizedBox.shrink();
          }
          card = PickupCheckInCard(
            order: order,
            userId: _config.userId,
            busy: busy,
            gpsService: _config.gpsService,
            clock: _config.clock,
          );
        } else {
          if (!DropoffCheckInCard.showsFor(order)) {
            return const SizedBox.shrink();
          }
          card = DropoffCheckInCard(
            order: order,
            userId: _config.userId,
            busy: busy,
            delivery: delivery,
            gpsService: _config.gpsService,
            takeArrivalPhoto: _config.takeArrivalPhoto,
            clock: _config.clock,
          );
        }
        return Padding(padding: _config.padding, child: card);
      },
    );
  }
}
