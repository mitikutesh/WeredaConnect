import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/features/trip_listing/domain/repositories/base_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';

/// BLoC for managing trip listing state.
///
/// Handles creating, loading, filtering, and cancelling trip listings.
/// All operations go through the BaseTripListingRepository (mobile or web).
class TripListingBloc extends Bloc<TripListingEvent, TripListingState> {
  final BaseTripListingRepository _repository;

  /// Mobile-only: pulls all open trips into Isar before the Buyer browses the
  /// marketplace ([LoadOpenTrips]). Null on web (API-backed reads). A
  /// Trucker's own-scoped events never pull the market: they pull only the
  /// trucker's own trips (FUP-374, [MarketplaceSync.pullOwnTrips]).
  final MarketplaceSync? _marketplaceSync;

  /// Exposed for screens that need to query trips directly.
  BaseTripListingRepository get repository => _repository;

  TripListingBloc({
    required BaseTripListingRepository repository,
    MarketplaceSync? marketplaceSync,
  })  : _repository = repository,
        _marketplaceSync = marketplaceSync,
        super(const TripListingInitial()) {
    on<LoadTrips>(_onLoadTrips);
    on<LoadOpenTrips>(_onLoadOpenTrips);
    on<CreateTrip>(_onCreateTrip);
    on<CancelTrip>(_onCancelTrip);
    on<StartTrip>(_onStartTrip);
    on<MarkTripDelivered>(_onMarkTripDelivered);
    on<FilterTrips>(_onFilterTrips);
  }

  Future<void> _onLoadTrips(
    LoadTrips event,
    Emitter<TripListingState> emit,
  ) async {
    emit(const TripListingLoading());

    try {
      await _showOwnTrips(event.truckerId, emit);
    } on Object catch (e) {
      emit(TripListingError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  /// FUP-414: the trucker's stored trips paint at once (offline, or while
  /// the own-trip pull waits on flaky 3G). They are read again only when
  /// the pull changed a stored trip, and only while nothing else (a create,
  /// a cancel, a start, a filter) painted since. While the phone holds no
  /// trip of the trucker (a fresh login or install) the spinner stays until
  /// the pull is done, as on the home card (trip-listing-api 2.9.0): "No
  /// trips found" with the create button would invite a duplicate post.
  /// [fromWoreda] and [toWoreda] filter the route in memory: a Trucker MUST
  /// NOT see other truckers' trips, so this never reads the unscoped open
  /// trips.
  Future<void> _showOwnTrips(
    String truckerId,
    Emitter<TripListingState> emit, {
    String? fromWoreda,
    String? toWoreda,
  }) async {
    TripsLoaded loaded(List<Trip> all) {
      var trips = all;
      if (fromWoreda != null) {
        trips = trips.where((t) => t.fromWoreda == fromWoreda).toList();
      }
      if (toWoreda != null) {
        trips = trips.where((t) => t.toWoreda == toWoreda).toList();
      }
      return TripsLoaded(
        trips: trips,
        fromWoredaFilter: fromWoreda,
        toWoredaFilter: toWoreda,
      );
    }

    final stored = await _repository.getTripsByTrucker(truckerId);
    if (stored.isEmpty && _marketplaceSync != null) {
      final changed = await _refreshOwnTrips(truckerId);
      final trips =
          changed ? await _repository.getTripsByTrucker(truckerId) : stored;
      // Nothing else painted while the spinner showed.
      if (state is TripListingLoading) emit(loaded(trips));
      return;
    }

    final shown = loaded(stored);
    emit(shown);
    if (!await _refreshOwnTrips(truckerId)) return;
    final pulled = loaded(await _repository.getTripsByTrucker(truckerId));
    if (identical(state, shown)) emit(pulled);
  }

  /// FUP-374: bring the status the server set on the trucker's own trips
  /// (matched, delivered, a trip a no-show re-open opened again, FUP-384 a
  /// trip the server closed) into local storage. Best effort like
  /// [_refreshMarketplace]: offline the stored trips stand. No-op on web
  /// (null sync), whose list reads the server. True when the pull changed
  /// a stored trip.
  Future<bool> _refreshOwnTrips(String truckerId) async {
    final sync = _marketplaceSync;
    if (sync == null) return false;
    try {
      return await sync.pullOwnTrips(truckerId: truckerId);
    } on Object catch (e) {
      debugPrint('[TripListingBloc] own trip pull failed, '
          'showing the stored trips: $e');
      return false;
    }
  }

  Future<void> _onLoadOpenTrips(
    LoadOpenTrips event,
    Emitter<TripListingState> emit,
  ) async {
    emit(const TripListingLoading());

    try {
      // Buyer marketplace browse: refresh from the server first so the local
      // (offline-first) read below returns every trucker's open trips.
      await _refreshMarketplace();
      final trips = await _repository.getOpenTrips(
        fromWoreda: event.fromWoreda,
        toWoreda: event.toWoreda,
      );
      emit(
        TripsLoaded(
          trips: trips,
          fromWoredaFilter: event.fromWoreda,
          toWoredaFilter: event.toWoreda,
        ),
      );
    } on Object catch (e) {
      emit(TripListingError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  /// Pull all open trips into local storage so the Buyer's marketplace browse
  /// is not empty. Offline/transient failures are swallowed so cached data
  /// still renders (offline-first). No-op on web (null sync).
  Future<void> _refreshMarketplace() async {
    final sync = _marketplaceSync;
    if (sync == null) return;
    try {
      await sync.pullTrips();
    } on Object catch (e) {
      debugPrint('[TripListingBloc] trip pull failed, '
          'showing cached trips: $e');
    }
  }

  Future<void> _onCreateTrip(
    CreateTrip event,
    Emitter<TripListingState> emit,
  ) async {
    emit(const TripListingLoading());

    try {
      final trip = await _repository.createTrip(
        truckerId: event.truckerId,
        truckerName: event.truckerName,
        truckerPhone: event.truckerPhone,
        vehiclePlate: event.vehiclePlate,
        vehicleDescription: event.vehicleDescription,
        fromWoreda: event.fromWoreda,
        toWoreda: event.toWoreda,
        departureDate: event.departureDate,
        capacity: event.capacity,
        pricePerQuintal: event.pricePerQuintal,
        fromPlaceId: event.fromPlaceId,
        toPlaceId: event.toPlaceId,
      );
      emit(TripCreated(trip: trip));
    } on Object catch (e) {
      // Web sends the create at once: a duplicate of a trip the trucker
      // already has comes back here (trip-listing-api 2.10.0). On mobile the
      // queue reports it later (SyncOperationRejected).
      final duplicate =
          e is SyncRejectedException && isDuplicateListingMessage(e.message);
      emit(
        TripListingError(
          message: e.toString(),
          code: duplicate ? AppErrorCode.duplicateTrip : mapErrorToCode(e),
        ),
      );
    }
  }

  Future<void> _onCancelTrip(
    CancelTrip event,
    Emitter<TripListingState> emit,
  ) async {
    // Capture current trips for optimistic update
    final previousTrips =
        state is TripsLoaded ? (state as TripsLoaded).trips : <Trip>[];

    emit(const TripListingLoading());

    try {
      await _repository.cancelTrip(
        tripId: event.tripId,
        truckerId: event.truckerId,
      );

      // Optimistic update: mark the trip as cancelled locally.
      // The DynamoDB GSI is eventually consistent, so an immediate
      // reload may return stale data with the old status.
      final updatedTrips = previousTrips.map((t) {
        if (t.tripId == event.tripId) {
          t.status = TripStatus.cancelled;
        }
        return t;
      }).toList();
      emit(TripCancelled(trips: updatedTrips, tripId: event.tripId));
    } on Object catch (e) {
      emit(TripListingError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onStartTrip(
    StartTrip event,
    Emitter<TripListingState> emit,
  ) async {
    emit(const TripListingLoading());

    try {
      final trip = await _repository.startTrip(
        tripId: event.tripId,
        truckerId: event.truckerId,
      );
      emit(TripStarted(trip: trip));
    } on Object catch (e) {
      emit(TripListingError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onMarkTripDelivered(
    MarkTripDelivered event,
    Emitter<TripListingState> emit,
  ) async {
    emit(const TripListingLoading());

    try {
      final trip = await _repository.markDelivered(
        tripId: event.tripId,
        truckerId: event.truckerId,
      );
      emit(TripDelivered(trip: trip));
    } on Object catch (e) {
      emit(TripListingError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onFilterTrips(
    FilterTrips event,
    Emitter<TripListingState> emit,
  ) async {
    emit(const TripListingLoading());

    try {
      // Always scoped to the requesting trucker's own trips, the route
      // filtered in memory ([_showOwnTrips]).
      await _showOwnTrips(
        event.truckerId,
        emit,
        fromWoreda: event.fromWoreda,
        toWoreda: event.toWoreda,
      );
    } on Object catch (e) {
      emit(TripListingError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }
}
