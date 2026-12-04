import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/trip_listing/domain/trip_change_waiting.dart';

/// Abstract base for trip listing repositories.
///
/// Extracted from TripListingRepository so both mobile (Isar) and
/// web (HTTP-only) implementations can share the same BLoC interface.
abstract class BaseTripListingRepository {
  Future<Trip> createTrip({
    required String truckerId,
    required String truckerName,
    required String truckerPhone,
    required String fromWoreda,
    required String toWoreda,
    required DateTime departureDate,
    required double capacity,
    required double pricePerQuintal,
    String? vehiclePlate,
    String? vehicleDescription,
    String? fromPlaceId,
    String? toPlaceId,
  });

  Future<List<Trip>> getTripsByTrucker(String truckerId);

  Future<List<Trip>> getOpenTrips({
    String? fromWoreda,
    String? toWoreda,
  });

  Future<void> cancelTrip({
    required String tripId,
    required String truckerId,
  });

  Future<Trip> startTrip({
    required String tripId,
    required String truckerId,
  });

  Future<Trip> markDelivered({
    required String tripId,
    required String truckerId,
  });

  Future<List<({String from, String to})>> getRecentRoutes(
    String truckerId, {
    int limit = 5,
  });

  Future<Trip?> getMostRelevantTrip(String truckerId);

  /// A single trip by id, or null when it isn't reachable (not synced
  /// locally / offline on web). Used by chat threads to open the trip
  /// they're linked to.
  Future<Trip?> getTripById(String tripId);

  /// FUP-541: what change of the trip made on this device still waits to
  /// reach the server (the phone's sync queue: pending, on its way, or
  /// failed and to be sent again): its create, or a cancel, start or
  /// delivery ([TripChangeWaiting]); null when nothing waits. FUP-693: or
  /// [TripChangeWaiting.refused] when its create was refused for good and
  /// the phone kept it. The trucker's own trip detail marks it. Always null
  /// on web, which keeps no queue.
  Future<TripChangeWaiting?> changeWaiting(String tripId);

  /// [changeWaiting] for a whole list in one read of the queue: the trips
  /// among [tripIds] with a change still waiting, and which (My Trips). A
  /// trip with nothing waiting is not in the map. Always empty on web.
  Future<Map<String, TripChangeWaiting>> changesWaiting(
    Iterable<String> tripIds,
  );
}
