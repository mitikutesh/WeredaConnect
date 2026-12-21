import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';
import 'package:wereda_connect/core/models/order_check_in.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/sync/handoff_check_in_rules.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';

/// BLoC for managing order state.
///
/// Handles loading, filtering, accepting, rejecting, creating,
/// payment submission, and cancellation of orders.
/// All operations go through the BaseOrderRepository (mobile or web).
class OrderBloc extends Bloc<OrderEvent, OrderState> {
  final BaseOrderRepository _repository;

  /// Mobile-only: pulls the user's orders from the server into Isar before the
  /// offline-first local read below, so a farmer sees incoming buyer orders (the
  /// sync engine only uploads own writes). Null on web (API-backed reads).
  final MarketplaceSync? _marketplaceSync;

  /// The repository backing this bloc.
  ///
  /// Exposed so a short-lived, route-scoped [OrderBloc] (the order-detail
  /// screen) can reuse the same repository instance instead of sharing this
  /// app-root bloc. Loading a single order must NOT drive the shared list bloc
  /// through Loading/Error/SingleOrderLoaded states — the still-mounted list
  /// screen renders whatever the shared bloc last emitted, which is why a
  /// failed detail load previously left the list stuck on an error+retry view.
  BaseOrderRepository get repository => _repository;

  OrderBloc({
    required BaseOrderRepository repository,
    MarketplaceSync? marketplaceSync,
  })  : _repository = repository,
        _marketplaceSync = marketplaceSync,
        super(const OrderInitial()) {
    on<LoadUserOrders>(_onLoadUserOrders);
    on<FilterOrders>(_onFilterOrders);
    on<AcceptOrder>(_onAcceptOrder);
    on<RejectOrder>(_onRejectOrder);
    on<TruckerAcceptOrder>(_onTruckerAcceptOrder);
    on<TruckerDeclineOrder>(_onTruckerDeclineOrder);
    on<CreateOrder>(_onCreateOrder);
    on<SubmitPayment>(_onSubmitPayment);
    on<CancelOrder>(_onCancelOrder);
    on<UpdateDropoffNote>(_onUpdateDropoffNote);
    on<UpdateDeliveryLocation>(_onUpdateDeliveryLocation);
    on<CheckInAtPickup>(_onCheckInAtPickup);
    on<CheckInAtDropoff>(_onCheckInAtDropoff);
    on<LoadOrderById>(_onLoadOrderById);
  }

  Future<void> _onLoadUserOrders(
    LoadUserOrders event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _refreshOrders(event.userId, event.role);
      final orders = await _repository.getOrdersByUser(
        event.userId,
        role: event.role,
      );
      emit(OrdersLoaded(orders: orders));
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onFilterOrders(
    FilterOrders event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _refreshOrders(event.userId, event.role);
      final yourTurn = event.statusFilter == ordersFilterYourTurn;
      final orders = await _repository.getOrdersByUser(
        event.userId,
        role: event.role,
        statusFilter: yourTurn ? 'funded' : event.statusFilter,
      );
      emit(
        OrdersLoaded(
          orders: yourTurn
              ? [
                  for (final order in orders)
                    if (canFarmerRespond(order, event.userId) ||
                        canTruckerRespond(order, event.userId))
                      order,
                ]
              : orders,
          statusFilter: event.statusFilter,
        ),
      );
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  /// Pull the user's orders from the server into local Isar so a farmer sees
  /// incoming buyer orders they didn't author. Best-effort: offline or a failed
  /// pull falls back to whatever is already cached locally (offline-first).
  /// No-op on web (null sync — the web repo reads the API directly).
  Future<void> _refreshOrders(String userId, String? role) async {
    final sync = _marketplaceSync;
    if (sync == null) return;
    try {
      await sync.pullOrders(userId: userId, role: role);
    } on Object {
      // Offline-first: ignore and read the local cache.
    }
  }

  /// The server's copy of an order just placed, read without moving this
  /// bloc's state: the phone's own copy has none of the terms the server
  /// fixed at create. Null while the order waits to upload; errors (offline)
  /// propagate.
  Future<Order?> serverCopyOf(String orderId) =>
      _marketplaceSync?.pullOrder(orderId) ?? _repository.getOrderById(orderId);

  Future<void> _onAcceptOrder(
    AcceptOrder event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.acceptOrder(event.orderId, event.farmerId);
      emit(const OrderAccepted());
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onRejectOrder(
    RejectOrder event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.rejectOrder(
        event.orderId,
        event.farmerId,
        reason: event.reason,
        declineReason: event.declineReason,
      );
      emit(const OrderRejected());
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onTruckerAcceptOrder(
    TruckerAcceptOrder event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.respondAsTrucker(
        event.orderId,
        event.truckerId,
        accept: true,
      );
      emit(const TruckerResponded(accepted: true));
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onTruckerDeclineOrder(
    TruckerDeclineOrder event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.respondAsTrucker(
        event.orderId,
        event.truckerId,
        accept: false,
        declineReason: event.declineReason,
      );
      emit(const TruckerResponded(accepted: false));
    } on Object catch (e) {
      // FUP-552: a drop-out of an accepted order may ask for a password.
      emit(_stepUpOtherError(e, event));
    }
  }

  Future<void> _onCreateOrder(
    CreateOrder event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      final order = await _repository.createOrder(
        listingId: event.listingId,
        buyerId: event.buyerId,
        farmerId: event.farmerId,
        buyerName: event.buyerName,
        farmerName: event.farmerName,
        cropType: event.cropType,
        quantity: event.quantity,
        pricePerUnit: event.pricePerUnit,
        tripId: event.tripId,
        truckerId: event.truckerId,
        truckerName: event.truckerName,
        transportCost: event.transportCost,
        commissionRate: event.commissionRate,
        dropoffNote: event.dropoffNote,
        deliveryPoint: event.deliveryPoint,
      );
      emit(OrderCreated(order: order));
    } on Object catch (e) {
      final code = mapErrorToCode(e);
      emit(
        OrderError(
          message: e.toString(),
          // A refused create names the listing's or trip's owner as
          // restricted (spec A7), not the buyer (web; mobile explains it
          // through syncRejectionErrorCode).
          code: code == AppErrorCode.reputationRestricted
              ? AppErrorCode.counterpartyRestricted
              : code,
        ),
      );
    }
  }

  Future<void> _onSubmitPayment(
    SubmitPayment event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.submitPayment(
        event.orderId,
        event.cbeTransactionId,
        paymentMethod: event.paymentMethod,
      );
      emit(const PaymentSubmitted());
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onCancelOrder(
    CancelOrder event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.cancelOrder(
        event.orderId,
        event.userId,
        reason: event.reason,
        acceptedFee: event.acceptedFee,
      );
      emit(const OrderCancelled());
    } on Object catch (e) {
      emit(_stepUpOtherError(e, event));
    }
  }

  /// FUP-552: a cancel or a drop-out the server refused for a fresh password
  /// (AUTH_040; web sends both at once, the phone queues them and its sync
  /// prompts) is no payment: neutral words, and [event] to send again after
  /// the prompt ([OrderError.stepUpRetry]). Any other failure as usual.
  static OrderError _stepUpOtherError(Object error, OrderEvent event) {
    final code = mapErrorToCode(error);
    if (code != AppErrorCode.stepUpRequired) {
      return OrderError(message: error.toString(), code: code);
    }
    return OrderError(
      message: error.toString(),
      code: AppErrorCode.stepUpOtherRequired,
      stepUpRetry: event,
    );
  }

  Future<void> _onUpdateDropoffNote(
    UpdateDropoffNote event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.updateDropoffNote(
        event.orderId,
        event.buyerId,
        event.dropoffNote,
      );
      emit(const DropoffNoteSaved());
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onUpdateDeliveryLocation(
    UpdateDeliveryLocation event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      await _repository.updateDeliveryLocation(
        event.orderId,
        event.buyerId,
        event.point,
      );
      emit(const DeliveryLocationSaved());
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  /// ESC-34 (FUP-285): the arrival check-in. A repeat sends nothing and
  /// says it was already given. A refusal on web (sent at once) is said
  /// through its `CHECKIN_*` code, then the order is read again quietly: a
  /// late check-in the server kept for review shows on it.
  Future<void> _onCheckInAtPickup(
    CheckInAtPickup event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      final sent = await _repository.checkIn(
        event.orderId,
        event.userId,
        kind: event.kind,
        fix: event.fix,
      );
      emit(CheckInSaved(kind: event.kind, alreadyGiven: !sent));
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
      if (e is SyncRejectedException) {
        await _onReloadOrderQuietly(
          LoadOrderById(orderId: event.orderId, quiet: true),
          emit,
        );
      }
    }
  }

  /// ESC-36 (FUP-336): the trucker's drop-off check-in, after the arrival
  /// photo. As for the arrival check-in: a repeat sends nothing and says so,
  /// and a refusal on web is said with the drop-off texts of its `CHECKIN_*`
  /// code, then the order is read again quietly.
  Future<void> _onCheckInAtDropoff(
    CheckInAtDropoff event,
    Emitter<OrderState> emit,
  ) async {
    emit(const OrderLoading());
    try {
      final sent = await _repository.checkInAtDropoff(
        event.orderId,
        event.userId,
        deliveryId: event.deliveryId,
        fix: event.fix,
        arrivalPhotoRef: event.arrivalPhotoRef,
      );
      emit(
        CheckInSaved(kind: CheckInKind.arrivedDropoff, alreadyGiven: !sent),
      );
    } on Object catch (e) {
      final code =
          e is SyncRejectedException && isCheckInRefusalMessage(e.message)
              ? checkInErrorCode(e.message, kind: CheckInKind.arrivedDropoff)
              : mapErrorToCode(e);
      emit(OrderError(message: e.toString(), code: code));
      if (e is SyncRejectedException) {
        await _onReloadOrderQuietly(
          LoadOrderById(orderId: event.orderId, quiet: true),
          emit,
        );
      }
    }
  }

  Future<void> _onLoadOrderById(
    LoadOrderById event,
    Emitter<OrderState> emit,
  ) async {
    if (event.quiet) {
      await _onReloadOrderQuietly(event, emit);
      return;
    }
    emit(const OrderLoading());
    try {
      final order = await _repository.getOrderById(event.orderId);
      if (order != null) {
        emit(SingleOrderLoaded(order: order));
      } else {
        emit(
          const OrderError(
            message: 'Order not found',
            code: AppErrorCode.notFound,
          ),
        );
      }
    } on Object catch (e) {
      emit(OrderError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  /// ESC-23: the quiet reload of [LoadOrderById]. The order on screen stays
  /// when the read fails or finds nothing, and while an action or another
  /// load runs (its own result settles the screen).
  Future<void> _onReloadOrderQuietly(
    LoadOrderById event,
    Emitter<OrderState> emit,
  ) async {
    try {
      final order = await _repository.getOrderById(event.orderId);
      if (order == null || state is OrderLoading) return;
      emit(SingleOrderLoaded(order: order));
    } on Object {
      // The order already shown stays.
    }
  }
}
