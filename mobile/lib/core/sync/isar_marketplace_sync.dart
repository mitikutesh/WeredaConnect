import 'dart:convert';

import 'package:isar/isar.dart';

import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/crop_status_wire.dart';
import 'package:wereda_connect/core/models/message.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';
import 'package:wereda_connect/core/models/order_status_sets.dart';
import 'package:wereda_connect/core/models/order_status_wire.dart';
import 'package:wereda_connect/core/models/rating.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/models/trip_capacity.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/models/trip_departure.dart';
import 'package:wereda_connect/core/models/owner_reputation_wire.dart';
import 'package:wereda_connect/core/sync/delivery_photo_rules.dart';
import 'package:wereda_connect/core/sync/dropoff_check_in_preflight.dart';
import 'package:wereda_connect/core/sync/handoff_check_in_rules.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/order_lead_store.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_cleanup.dart';
import 'package:wereda_connect/features/crop_listing/domain/crop_photos.dart';

/// Isar-backed [MarketplaceSync] (mobile only — imports Isar, so it is
/// constructed exclusively from `run_mobile.dart`, never on web).
///
/// Fetches the marketplace from the API (`GET /crops?status=available`,
/// `GET /trips?status=open`, following pagination) and caches it in Isar so
/// the existing offline-first browse + matching queries have data to read.
///
/// Quantity unit note: the server returns crop quantity under the key
/// `quantityKg`, but the value is the quintal figure the farmer entered — no
/// kg/quintal conversion happens anywhere in the stack (the key is a
/// historical misnomer). We therefore store it verbatim into
/// [CropListing.quantity], which the whole app treats as quintals, so
/// matching (`quantity >= quantityNeeded`, both quintals) stays consistent.
class IsarMarketplaceSync implements MarketplaceSync {
  final ApiClient _api;
  final Isar _isar;
  final Future<String?> Function()? _getCurrentUserId;

  /// FUP-122: where the trip pull keeps the server's `orderLeadHours` for
  /// the offline match suggestions.
  final OrderLeadStore _orderLeadStore;

  /// Skip re-pulling a collection if it was refreshed within this window. A
  /// Buyer browsing then immediately running "Find matches" would otherwise
  /// trigger two back-to-back full network fetches + Isar rewrites, which is
  /// costly on the 2GB-RAM / 3G target devices (CLAUDE.md core principles).
  static const _minRefreshInterval = Duration(seconds: 30);
  DateTime? _lastCropPull;
  DateTime? _lastTripPull;
  DateTime? _lastDeliveryPull;
  DateTime? _lastOrderPull;

  /// BUG-37: the order pull on its way, and its `userId|role`.
  Future<void>? _orderPull;
  String? _orderPullKey;
  DateTime? _lastOwnTripPull;

  /// The trucker [_lastOwnTripPull] was for: another account signed in on
  /// the same phone is not throttled by the last one's pull.
  String? _lastOwnTripTruckerId;

  /// FUP-385: the own-trip pull on its way, and its trucker. A load that
  /// asks for the same trucker meanwhile waits for it instead of returning
  /// before the trips land.
  Future<bool>? _ownTripPull;
  String? _ownTripPullTruckerId;

  /// FUP-385: the truckers whose own trips this run of the app read to the
  /// last page. Until then a pull reads every page; after it a pull may stop
  /// early ([_ownTripPagingDone]).
  final Set<String> _ownTripHistoryRead = {};

  /// FUP-385: a delivered trip that departed this long ago is history: the
  /// own-trip pull may stop paging at it, and a stored trip that is not
  /// delivered keeps the paging going only while its departure is within
  /// this window or ahead.
  static const _ownTripSettledAge = Duration(days: 14);

  /// FUP-384: at most this many trips the own list left out are read by id
  /// in one pull (one small request each on 3G); the rest wait for the next.
  static const _ownTripGoneReadsPerPull = 10;

  /// FUP-384: a trip the phone created this recently is never read by id
  /// when the own list leaves it out: the server's reads may not show a
  /// create that just landed yet, and a 404 would close a live trip.
  static const _ownTripGoneReadAge = Duration(minutes: 10);

  /// FUP-384: the code `GET /trips/{id}` sends with its 404 for a cancelled
  /// or missing trip (trip-listing-api.md, Get Single Trip).
  static const _tripNotFoundCode = 'TRIP_NOT_FOUND';

  /// FUP-498: the farmer's own-listing pull, throttled per farmer like the
  /// own-trip pull, and the one on its way.
  DateTime? _lastOwnCropPull;
  String? _lastOwnCropFarmerId;
  Future<bool>? _ownCropPull;
  String? _ownCropPullFarmerId;

  final DateTime Function() _clock;

  /// FUP-488: deletes the photo files of the crop listings this sync
  /// removes from the phone.
  final CropPhotoCleanup _photoCleanup;

  IsarMarketplaceSync({
    required ApiClient api,
    required Isar isar,
    Future<String?> Function()? getCurrentUserId,
    OrderLeadStore? orderLeadStore,
    DateTime Function()? clock,
    CropPhotoCleanup? photoCleanup,
  })  : _api = api,
        _isar = isar,
        _getCurrentUserId = getCurrentUserId,
        _orderLeadStore = orderLeadStore ?? OrderLeadStore(),
        _clock = clock ?? DateTime.now,
        _photoCleanup = photoCleanup ?? CropPhotoCleanup(isar: isar);

  @override
  Future<void> pullAll() async {
    await pullCrops();
    await pullTrips();
  }

  @override
  Future<void> pullCrops() async {
    if (_isFresh(_lastCropPull)) return;
    final (crops, deletedIds) = await _fetchCrops();
    final userId = await _currentUserId();

    var staleWithPhotos = const <String>[];
    await _isar.writeTxn(() async {
      staleWithPhotos = await _deleteStaleCrops(userId);
      // FUP-149: a deleted listing the server still sends is removed, the
      // farmer's own copy included (the stale delete above keeps those),
      // never stored as `active`.
      await _isar.cropListings.deleteAllByListingId(deletedIds);
      await _keepLocalPhotos(crops);
      await _isar.cropListings.putAllByListingId(crops);
    });
    _lastCropPull = _clock();
    await _photoCleanup.afterRemoval([...staleWithPhotos, ...deletedIds]);
  }

  @override
  Future<void> pullTrips() async {
    if (_isFresh(_lastTripPull)) return;
    final (trips, orderLeadHours) = await _fetchTrips();
    final userId = await _currentUserId();

    await _isar.writeTxn(() async {
      await _deleteStaleTrips(userId);
      await _isar.trips.putAllByTripId(trips);
    });
    // FUP-122: kept with the trips it came with; none from the server
    // (before trip-listing-api 2.3.0) forgets the old value.
    await _orderLeadStore.write(orderLeadHours);
    _lastTripPull = _clock();
  }

  /// FUP-374: the trucker's own trips with the status the server holds. The
  /// server moves a trucker's trip without any upload from this phone
  /// (`matched` at a funding, `delivered`, an admin's no-show re-open that
  /// opens a trip the order cron closed as `open` or `matched` again,
  /// trip-listing-api 2.7.0), and a phone that learned of the close from a
  /// conflict answer holds the row as `cancelled` and refuses to start it.
  /// Server wins as in [pullOrders]: a row with a trip upload still on its
  /// way is skipped (its own outcome settles it), and a server copy older
  /// than the stored row (the trucker index lags a change just synced) is
  /// skipped. The place ids, which only this phone keeps, stay on the row,
  /// and so do the stored trucker name and phone when the server's row has
  /// none (FUP-385, as the conflict resolver keeps them). Nothing is deleted.
  /// A trip of another trucker in the answer is never stored.
  ///
  /// FUP-384 (trip-listing-api 2.12.0): the server never lists a cancelled
  /// trip (the order cron's close of a trip that left unbooked, `expired`,
  /// or a cancel on the web), so a stored `open` or `matched` trip the pages
  /// read leave out is read by id, and a `404 TRIP_NOT_FOUND` stores it as
  /// `cancelled` ([_closeUnlistedOwnTrips]).
  ///
  /// FUP-385 (trip-listing-api 2.9.0): the throttle is stamped when the pull
  /// starts, and a call for the same trucker while it is on its way waits
  /// for it. The first pull of a run reads every page; later ones stop at
  /// the page that ends on a trip this phone already holds as delivered and
  /// that departed more than [_ownTripSettledAge] ago ([_ownTripPagingDone]).
  /// FUP-415: each page is stored as it arrives, so a page that fails leaves
  /// the ones before it stored, and the history counts as read only once
  /// the last page is in. The failure ends the pull: its error propagates,
  /// unless an earlier page stored a change, then the answer is true so the
  /// screen shows that change now.
  /// True when the pull stored a trip that is new to the phone or changed
  /// (so a screen that painted the stored trips reads them again); false
  /// when it was throttled or found nothing new.
  @override
  Future<bool> pullOwnTrips({required String truckerId}) {
    if (truckerId.isEmpty) return Future.value(false);
    final onItsWay = _ownTripPull;
    if (onItsWay != null && _ownTripPullTruckerId == truckerId) {
      return onItsWay;
    }
    if (_lastOwnTripTruckerId == truckerId && _isFresh(_lastOwnTripPull)) {
      return Future.value(false);
    }
    // Stamped before the request: a failed pull is not repeated within the
    // window either (offline, the next load would fail the same way).
    _lastOwnTripPull = _clock();
    _lastOwnTripTruckerId = truckerId;
    final pull = _pullOwnTrips(truckerId);
    _ownTripPull = pull;
    _ownTripPullTruckerId = truckerId;
    return pull.whenComplete(() {
      if (identical(_ownTripPull, pull)) _ownTripPull = null;
    });
  }

  /// FUP-374: the trucker's own trips, all statuses (`GET /trips?truckerId=`,
  /// the request the web hero card makes). No `status`: `status=open` would
  /// leave out the trips the server moved on. FUP-385: every page until this
  /// run has read them all once, then up to the page [_ownTripPagingDone]
  /// accepts.
  Future<bool> _pullOwnTrips(String truckerId) async {
    // FUP-384: read before the first page. A trip whose upload lands while
    // the list is on its way may be missing from the list and from a read
    // by id right after, so it is never closed by this pull.
    final unsettledAtStart = await _unsettledTripIds();
    final mayStop = _ownTripHistoryRead.contains(truckerId);
    final stored = mayStop
        ? await _isar.trips.filter().truckerIdEqualTo(truckerId).findAll()
        : const <Trip>[];
    final now = _clock();
    final listed = <Trip>[];
    var changed = false;
    var lastPage = false;
    String? nextToken;
    while (true) {
      final (List<Trip>, String?) answer;
      try {
        answer = await _fetchOwnTripPage(truckerId, nextToken);
      } on Object {
        // FUP-415: the pages stored before the failed one are shown at once;
        // the history stays unread, so the next pull reads every page.
        if (changed) return true;
        rethrow;
      }
      final (page, next) = answer;
      listed.addAll(page);
      if (await _storeOwnTrips(truckerId, page)) changed = true;
      if (next == null || next.isEmpty) {
        lastPage = true;
        _ownTripHistoryRead.add(truckerId);
        break;
      }
      if (mayStop && _ownTripPagingDone(page, listed, stored, now)) break;
      nextToken = next;
    }
    final closed = await _closeUnlistedOwnTrips(
      truckerId,
      listed,
      lastPage: lastPage,
      unsettledAtStart: unsettledAtStart,
    );
    return changed || closed;
  }

  /// Stores one page of the trucker's own trips, server wins (see
  /// [pullOwnTrips]); true when a trip is new to the phone or moved.
  Future<bool> _storeOwnTrips(String truckerId, List<Trip> trips) async {
    var changed = false;
    await _isar.writeTxn(() async {
      // Read inside the write so a change queued while the request was in
      // flight wins over the server copy.
      final unsettled = await _unsettledTripIds();
      for (final trip in trips) {
        if (trip.tripId.isEmpty || trip.truckerId != truckerId) continue;
        if (unsettled.contains(trip.tripId)) continue;
        final existing =
            await _isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
        if (existing != null) {
          if (trip.version < existing.version) continue;
          trip
            ..id = existing.id
            ..fromPlaceId = existing.fromPlaceId
            ..toPlaceId = existing.toPlaceId;
          // An older server row without them reads as empty.
          if (trip.truckerName.isEmpty) trip.truckerName = existing.truckerName;
          if (trip.truckerPhone.isEmpty) {
            trip.truckerPhone = existing.truckerPhone;
          }
        }
        if (existing == null || _ownTripMoved(existing, trip)) changed = true;
        await _isar.trips.put(trip);
      }
    });
    return changed;
  }

  /// FUP-384: `GET /trips/{id}` answers a cancelled trip with 404 and the
  /// own list leaves it out, so a trip the phone holds as `open` or
  /// `matched` stayed so after the order cron closed it (`expired`) or a
  /// cancel on the web. Such a trip the pages read leave out is read by id,
  /// newest created first and at most [_ownTripGoneReadsPerPull] a pull, and
  /// a 404 stores it as `cancelled`. Its version stays: a re-open the server
  /// makes later comes with a higher one, which the pull takes. The pages
  /// come newest created first, so they hold every trip created after the
  /// last one listed, and all of them once [lastPage] is in; a trip created
  /// before that is not asked about. Never read: a trip with a trip upload
  /// on its way or a refused create when the pull started
  /// ([unsettledAtStart]) or now ([_unsettledTripIds]), or one created in
  /// the last [_ownTripGoneReadAge]. Only the server's own 404
  /// (`TRIP_NOT_FOUND`) closes a trip. A 200 changes nothing (the trucker
  /// index lags; a later list brings the row), and any other answer (a 404
  /// without that code, offline, 403, 5xx) ends the reads of this pull. True
  /// when it stored a trip as `cancelled`.
  Future<bool> _closeUnlistedOwnTrips(
    String truckerId,
    List<Trip> listed, {
    required bool lastPage,
    required Set<String> unsettledAtStart,
  }) async {
    final listedIds = {for (final t in listed) t.tripId};
    // Not the last page: the paging stopped after a page with trips in it.
    final readSince = lastPage ? null : listed.last.createdAt;
    final createdBefore = _clock().subtract(_ownTripGoneReadAge);
    final unsettled = {...unsettledAtStart, ...await _unsettledTripIds()};
    final unlisted = (await _isar.trips
            .filter()
            .truckerIdEqualTo(truckerId)
            .group(
              (q) => q
                  .statusEqualTo(TripStatus.open)
                  .or()
                  .statusEqualTo(TripStatus.matched),
            )
            .sortByCreatedAtDesc()
            .findAll())
        .where(
          (t) =>
              t.tripId.isNotEmpty &&
              !listedIds.contains(t.tripId) &&
              !unsettled.contains(t.tripId) &&
              t.createdAt.isBefore(createdBefore) &&
              (readSince == null || t.createdAt.isAfter(readSince)),
        )
        .take(_ownTripGoneReadsPerPull);

    final gone = <String, int>{};
    for (final trip in unlisted) {
      try {
        await _api.get<Map<String, dynamic>>('/trips/${trip.tripId}');
      } on NotFoundException catch (e) {
        // A 404 of a route or a proxy says nothing about the trip.
        if (e.code != _tripNotFoundCode) break;
        gone[trip.tripId] = trip.version;
      } on Object {
        break;
      }
    }
    if (gone.isEmpty) return false;

    var changed = false;
    await _isar.writeTxn(() async {
      final unsettledNow = await _unsettledTripIds();
      for (final MapEntry(key: tripId, value: version) in gone.entries) {
        if (unsettledNow.contains(tripId)) continue;
        final row = await _isar.trips.getByTripId(tripId);
        // A change stored while the reads were on their way stands.
        if (row == null ||
            row.version != version ||
            (row.status != TripStatus.open &&
                row.status != TripStatus.matched)) {
          continue;
        }
        await _isar.trips.put(row..status = TripStatus.cancelled);
        changed = true;
      }
    });
    return changed;
  }

  /// The trips whose server copy, or absence from the own list, says
  /// nothing yet: a trip operation still on its way (pending, syncing, or
  /// failed and to be sent again), or a refused create the server never
  /// held, as [_unsettledListingIds] for listings.
  Future<Set<String>> _unsettledTripIds() async {
    final ops = await _isar.syncOperations
        .filter()
        .entityTypeEqualTo('trip')
        .not()
        .statusEqualTo(SyncStatus.synced)
        .findAll();
    return {
      for (final op in ops)
        if (op.action == 'create' || !SyncQueue.isRejected(op)) op.entityId,
    };
  }

  /// The server's [listed] copy differs from the [stored] row: another
  /// version or status, or another `updatedAt` (a booking moves the trip's
  /// `updatedAt` and room, not its `version`).
  static bool _ownTripMoved(Trip stored, Trip listed) =>
      stored.version != listed.version ||
      stored.status != listed.status ||
      !stored.updatedAt.isAtSameMomentAs(listed.updatedAt);

  /// FUP-498: the throttle is stamped when the pull starts, as for the own
  /// trips, so a failed pull (offline) is not repeated within the window.
  /// BUG-31 (FUP-520): the listed rows are stored too, so the farmer's
  /// listings reach a phone that holds none (a new install) and a listing
  /// the server moved (`reserved`, `sold`, an edit made elsewhere) shows its
  /// state. True when a listing was removed, added or changed.
  @override
  Future<bool> pullOwnCrops({required String farmerId}) {
    if (farmerId.isEmpty) return Future.value(false);
    final onItsWay = _ownCropPull;
    if (onItsWay != null && _ownCropPullFarmerId == farmerId) {
      return onItsWay;
    }
    if (_lastOwnCropFarmerId == farmerId && _isFresh(_lastOwnCropPull)) {
      return Future.value(false);
    }
    _lastOwnCropPull = _clock();
    _lastOwnCropFarmerId = farmerId;
    final pull = _pullOwnCrops(farmerId);
    _ownCropPull = pull;
    _ownCropPullFarmerId = farmerId;
    return pull.whenComplete(() {
      if (identical(_ownCropPull, pull)) _ownCropPull = null;
    });
  }

  Future<bool> _pullOwnCrops(String farmerId) async {
    // Read before the request: a change that reaches the server while the
    // list is on its way may be missing from it.
    final unsettled = await _unsettledListingIds();
    final stored =
        await _isar.cropListings.filter().farmerIdEqualTo(farmerId).findAll();
    final candidates = {
      for (final listing in stored)
        if (listing.listingId.isNotEmpty &&
            !unsettled.contains(listing.listingId))
          listing.listingId,
    };

    final (listed, listedIds) = await _fetchOwnCrops(farmerId);
    final gone = <String>[];
    for (final listingId in candidates.difference(listedIds)) {
      // The farmer index can lag a create that just synced, so the
      // listing's own read decides, as for a reverted listing (FUP-149).
      final (:row, gone: notFound) =
          await _readOwnRow('/crops/$listingId', 'crop');
      if (notFound || (row != null && isDeletedCropRow(row))) {
        gone.add(listingId);
      }
    }
    if (gone.isEmpty && listed.isEmpty) return false;

    var changed = false;
    var removedIds = const <String>[];
    await _isar.writeTxn(() async {
      // A change queued while the reads were on their way keeps its listing
      // and wins over the server copy.
      final unsettledNow = await _unsettledListingIds();
      removedIds = gone.where((id) => !unsettledNow.contains(id)).toList();
      final removed = await _isar.cropListings.deleteAllByListingId(removedIds);
      if (removed > 0) changed = true;

      // BUG-31 (FUP-520): store the farmer's own rows, server wins, as the
      // own-trip pull does. A phone that holds none of them (a new install)
      // gets them here.
      for (final listing in listed) {
        if (unsettledNow.contains(listing.listingId)) continue;
        final existing =
            await _isar.cropListings.getByListingId(listing.listingId);
        if (existing != null) {
          // The same id held under another farmer is not this farmer's row.
          if (existing.farmerId != farmerId) continue;
          // The farmer index lags a change just synced.
          if (listing.version < existing.version) continue;
          listing
            ..id = existing.id
            // Only this phone keeps the place id and the files it took.
            ..placeId = existing.placeId
            ..audioNoteRef ??= existing.audioNoteRef;
          if (existing.photos.isNotEmpty) {
            listing.photos = mergeLocalPhotos(listing.photos, existing.photos);
          }
          // An older server row without them reads as empty.
          if (listing.farmerName.isEmpty) {
            listing.farmerName = existing.farmerName;
          }
          if (listing.farmerPhone.isEmpty) {
            listing.farmerPhone = existing.farmerPhone;
          }
        }
        if (existing == null || _ownCropMoved(existing, listing)) {
          changed = true;
        }
        await _isar.cropListings.put(listing);
      }
    });
    await _photoCleanup.afterRemoval(removedIds);
    return changed;
  }

  /// The server's [listed] copy differs from the [stored] row: another
  /// version, status or `updatedAt`, or other stock (an order takes stock
  /// without an upload from this phone).
  static bool _ownCropMoved(CropListing stored, CropListing listed) =>
      stored.version != listed.version ||
      stored.status != listed.status ||
      stored.quantity != listed.quantity ||
      !stored.updatedAt.isAtSameMomentAs(listed.updatedAt);

  /// FUP-498: the listings whose absence from the farmer's own list says
  /// nothing: a `crop_listing` operation of theirs is still on its way
  /// (pending, syncing, or failed and to be sent again), or the server
  /// refused their create for good and so never held them.
  Future<Set<String>> _unsettledListingIds() async {
    final ops = await _isar.syncOperations
        .filter()
        .entityTypeEqualTo('crop_listing')
        .not()
        .statusEqualTo(SyncStatus.synced)
        .findAll();
    return {
      for (final op in ops)
        if (op.action == 'create' || !SyncQueue.isRejected(op)) op.entityId,
    };
  }

  @override
  Future<void> pullDeliveries() async {
    if (_isFresh(_lastDeliveryPull)) return;
    final userId = await _currentUserId();
    if (userId == null || userId.isEmpty) return;
    final deliveries = await _fetchDeliveries(userId);
    // entityIds of local delivery writes not yet confirmed synced. A buyer who
    // just confirmed delivery offline must not have that overwritten by an older
    // server view before the queued upload lands.
    final pendingIds = await _entityIdsWithPendingUploads();

    await _isar.writeTxn(() async {
      for (final d in deliveries) {
        if (pendingIds.contains(d.deliveryId)) continue;
        final existing = await _isar.deliverys
            .filter()
            .deliveryIdEqualTo(d.deliveryId)
            .findFirst();
        if (existing != null) {
          // Never regress to an older server version than what we already hold.
          if (d.version < existing.version) continue;
          d.id = existing.id;
          // FRD-12: until the server holds a handoff photo, this phone keeps
          // the path of the one it took (its upload waits in the queue).
          d.pickupPhotoRef ??= _localPhotoPath(existing.pickupPhotoRef);
          d.dropoffPhotoRef ??= _localPhotoPath(existing.dropoffPhotoRef);
          // ESC-36 (FUP-336): the same for the trucker's arrival photo.
          d.arrivalPhotoRef ??= _localPhotoPath(existing.arrivalPhotoRef);
        }
        await _isar.deliverys.put(d);
      }
    });
    _lastDeliveryPull = _clock();
  }

  /// BUG-37: a call while a pull for the same user and role is on its way
  /// waits for that one instead of fetching the orders a second time (the
  /// Home tiles and the Action needed card both ask when Home opens).
  @override
  Future<void> pullOrders({required String userId, String? role}) {
    if (userId.isEmpty) return Future.value();
    final key = '$userId|$role';
    final onItsWay = _orderPull;
    if (onItsWay != null && _orderPullKey == key) return onItsWay;
    if (_isFresh(_lastOrderPull)) return Future.value();
    final pull = _pullOrders(userId, role);
    _orderPull = pull;
    _orderPullKey = key;
    return pull.whenComplete(() {
      if (identical(_orderPull, pull)) _orderPull = null;
    });
  }

  Future<void> _pullOrders(String userId, String? role) async {
    final orders = await _fetchOrders(userId, role);
    // entityIds of local order writes not yet confirmed synced — a buyer who
    // just placed/paid offline must not have it overwritten by an older server
    // view before the queued upload lands.
    final pendingIds = await _entityIdsWithPendingUploads();

    await _isar.writeTxn(() async {
      for (final o in orders) {
        if (pendingIds.contains(o.orderId)) continue;
        final existing =
            await _isar.orders.filter().orderIdEqualTo(o.orderId).findFirst();
        if (existing != null) {
          // Never regress to an older server version than what we already hold.
          if (o.version < existing.version) continue;
          o.id = existing.id;
        }
        await _isar.orders.put(o);
      }
    });
    _lastOrderPull = _clock();
  }

  @override
  Future<Order?> pullOrder(String orderId) async {
    if (await _hasOpenUploads('order', orderId)) return null;
    final server = await _getServerOrder(orderId);
    if (server == null || server.orderId != orderId) return null;
    await _isar.writeTxn(() async {
      // A change made while the read was in flight wins over the server copy.
      if (await _hasOpenUploads('order', orderId)) return;
      final existing =
          await _isar.orders.filter().orderIdEqualTo(orderId).findFirst();
      if (existing != null) {
        if (server.version < existing.version) return;
        server.id = existing.id;
      }
      await _isar.orders.put(server);
    });
    return server;
  }

  /// `GET /orders/{id}`: the server's order, or null when the response holds
  /// none. Errors (offline, 404, 403) propagate.
  Future<Order?> _getServerOrder(String orderId) async {
    final data = await _api.get<Map<String, dynamic>>(
      '/orders/${Uri.encodeComponent(orderId)}',
    );
    // GET /orders/{id} returns {"order": {...}}; accept `item` and a bare
    // object too, like the web order repository.
    final envelope = data['order'] ?? data['item'];
    final map = envelope is Map<String, dynamic>
        ? envelope
        : (data.containsKey('orderId') ? data : null);
    return map == null ? null : _parseOrder(map);
  }

  /// Undo the local change of an order operation the server refused for
  /// good (the sync executor's `PermanentRejectionHandler`,
  /// sync-protocol.md 1.10.0). Server wins:
  /// - a refused `create` was never stored, so the local order is removed;
  /// - a refused update is replaced by the server's order
  ///   (`GET /orders/{id}`), unless another operation for it is still on its
  ///   way, whose own outcome settles the row; the order is removed when the
  ///   server says it does not exist or this user is not a party (404, 403);
  /// - when that read fails (offline, 401, 5xx) the local version goes back
  ///   to the lowest one its refused operations were based on, so the next
  ///   [pullOrders], which rejected operations no longer block, overwrites
  ///   the row.
  ///
  /// Every path clears the order pull stamp so that pull is not throttled.
  /// A delivery cancel refused after pickup (ESC-08), a refused or late
  /// delivery dispute (ESC-07) and a handoff refused for good (a typed code,
  /// T-1, a missing QR nonce, FUP-138, or its GPS, FUP-439) are undone the
  /// same way from `GET /deliveries/{id}`, never removing the delivery; only
  /// a refused delivery `create`, never stored, is removed (1.17.0). A
  /// message refused because its thread's contact is not open (ESC-48) was
  /// never stored, so
  /// its local copy is removed. A crop listing or trip change refused by
  /// reputation, bookings or active orders (ESC-12 part B, 1.17.0), by a
  /// phone number in its text or by an account under review (FUP-51) is
  /// undone with the order rules; any other refusal of those,
  /// `APP_UPDATE_REQUIRED` included, leaves the row alone. A refused arrival
  /// check-in (ESC-34, FUP-285) wrote nothing to the order, and its mark went
  /// with the rejected operation: the order is read again ([pullOrder], best
  /// effort), so a late one the server kept for review, or the judgement,
  /// shows; a drop-off check-in refused for its missing arrival photo also
  /// forgets the photo path the phone kept ([_forgetArrivalPhoto], FUP-336),
  /// and so does the arrival photo's own `delivery_photo` refused for good
  /// (FUP-373: the executor hands it over without announcing it), only when
  /// the kept path is that operation's file. A rating refused for its order
  /// (`RATING_FORBIDDEN`, FUP-546) was never stored, so its local copy is
  /// removed and the order no longer shows it as rated; the executor keeps
  /// a not-delivered refusal instead while [ratingAwaitsDelivery] holds.
  /// Other entity types are left alone.
  Future<void> revertRejected(SyncOperation operation, String message) async {
    if (operation.entityType == 'delivery') {
      await _revertRejectedDelivery(operation, message);
      return;
    }
    if (operation.entityType == deliveryPhotoEntityType) {
      final photo = parseDeliveryPhotoEntityId(operation.entityId);
      final path = _photoOperationPath(operation.data);
      if (photo != null && photo.type == arrivalPhotoType && path != null) {
        await _forgetArrivalPhoto(photo.deliveryId, onlyPath: path);
      }
      return;
    }
    if (operation.entityType == handoffCheckInEntityType) {
      final orderId = parseHandoffCheckInEntityId(operation.entityId)?.orderId;
      if (orderId == null) return;
      if (message.startsWith(CheckInRefusal.photoRequired)) {
        final deliveryId = dropoffCheckInDeliveryIdOf(operation.data);
        if (deliveryId != null) await _forgetArrivalPhoto(deliveryId);
      }
      _lastOrderPull = null;
      try {
        await pullOrder(orderId);
      } on Object {
        // Offline or not readable: the next pull shows the server's view.
      }
      return;
    }
    if (operation.entityType == 'crop_listing') {
      if (isRevertableListingRejectionMessage(message)) {
        await _revertRejectedListing(operation);
      }
      return;
    }
    if (operation.entityType == 'trip') {
      if (isRevertableTripRejectionMessage(message)) {
        await _revertRejectedTrip(operation);
      }
      return;
    }
    if (operation.entityType == 'message') {
      // WC-281: a held account's refused message (`FRAUD_ACCOUNT_HELD`) was
      // never stored by the server either, so it goes too.
      if (isMessageRefusedMessage(message) ||
          isFraudAccountHeldMessage(message) ||
          isLiteListingMessageForbidden(
            message,
            messageContextTypeOf(operation.data),
          )) {
        await _isar.writeTxn(() async {
          await _isar.messages
              .filter()
              .messageIdEqualTo(operation.entityId)
              .deleteAll();
        });
      }
      return;
    }
    if (operation.entityType == 'rating') {
      if (isRatingRefusalMessage(message)) {
        await _isar.writeTxn(
          () => _isar.ratings
              .filter()
              .ratingIdEqualTo(operation.entityId)
              .deleteAll(),
        );
      }
      return;
    }
    if (operation.entityType != 'order') return;
    final orderId = operation.entityId;
    _lastOrderPull = null;

    if (operation.action == 'create') {
      await _deleteLocalOrder(orderId);
      return;
    }
    if (await _hasOpenUploads(operation.entityType, orderId)) return;

    Order? server;
    try {
      server = await _getServerOrder(orderId);
    } on NotFoundException {
      await _deleteLocalOrder(orderId);
      return;
    } on AuthException catch (e) {
      if (e.statusCode == 403) {
        await _deleteLocalOrder(orderId);
        return;
      }
    } on Object {
      // Offline or a server error: fall back to the next pull below.
    }

    final restored = server;
    if (restored == null || restored.orderId != orderId) {
      await _restoreBaseVersion(operation);
      return;
    }
    await _isar.writeTxn(() async {
      // A change made while the read was in flight wins over the restore.
      if (await _hasOpenUploads(operation.entityType, orderId)) return;
      final existing =
          await _isar.orders.filter().orderIdEqualTo(orderId).findFirst();
      // No version guard: the local version is the refused optimistic one.
      if (existing != null) restored.id = existing.id;
      await _isar.orders.put(restored);
    });
  }

  /// ESC-08: the server refused a delivery cancel because the delivery was
  /// picked up meanwhile; ESC-07: it refused a dispute (the payment could not
  /// be frozen, or the 48-hour window had passed), so the delivery is still
  /// `delivered` there. Server wins, as for an order update: the local row
  /// is replaced by `GET /deliveries/{id}` unless another upload for it is on
  /// its way; when that read fails the version goes back for the next
  /// [pullDeliveries]. A refused `create` was never stored, so the local
  /// delivery is removed without a read, as for orders, listings and trips.
  /// FUP-672: a failed read after a refusal that says the server holds the
  /// delivery `pending` ([_serverHoldsPending]) also puts the phone's status
  /// back to `pending`, so Home offers "I have arrived" again at once.
  Future<void> _revertRejectedDelivery(
    SyncOperation operation,
    String message,
  ) async {
    final deliveryId = operation.entityId;
    _lastDeliveryPull = null;
    if (operation.action == 'create') {
      await _isar.writeTxn(
        () =>
            _isar.deliverys.filter().deliveryIdEqualTo(deliveryId).deleteAll(),
      );
      return;
    }
    if (await _hasOpenUploads(operation.entityType, deliveryId)) return;

    Delivery? server;
    try {
      final data =
          await _api.get<Map<String, dynamic>>('/deliveries/$deliveryId');
      // GET /deliveries/{id} returns {"delivery": {...}}.
      final envelope = data['delivery'];
      if (envelope is Map<String, dynamic>) server = _parseDelivery(envelope);
    } on Object {
      // Offline, a server error or no longer readable: the next pull decides.
    }

    final restored = server;
    if (restored == null || restored.deliveryId != deliveryId) {
      await _restoreBaseVersion(
        operation,
        backToPending: _serverHoldsPending(operation, message),
      );
      return;
    }
    await _isar.writeTxn(() async {
      // A change made while the read was in flight wins over the restore.
      if (await _hasOpenUploads(operation.entityType, deliveryId)) return;
      final existing = await _isar.deliverys
          .filter()
          .deliveryIdEqualTo(deliveryId)
          .findFirst();
      // No version guard: the local version is the refused optimistic one.
      if (existing != null) restored.id = existing.id;
      await _isar.deliverys.put(restored);
    });
  }

  /// FUP-672 (sync-protocol.md 1.82.0): whether a refused delivery
  /// [operation] says the server holds the delivery `pending`. The server
  /// moves a delivery to `pickedUp` only from `pending`, and checks a
  /// pickup's typed code, QR nonce and GPS after that rule, writing nothing
  /// when one fails: a pickup refused by one of those left it `pending`. A
  /// status change answered "Cannot transition from 'pending'" (FUP-493)
  /// says so itself. Not a pickup refused for a cancelled delivery
  /// (`DELIVERY_ALREADY_CANCELLED`, checked before that rule): the server
  /// holds it `cancelled`, which the next delivery pull brings.
  static bool _serverHoldsPending(SyncOperation operation, String message) {
    if (message.startsWith(deliveryTransitionFromPendingText)) return true;
    if (!isDeliveryCodeRejectionMessage(message) &&
        !isDeliveryNonceMissingMessage(message) &&
        !isDeliveryGpsProximityMessage(message)) {
      return false;
    }
    try {
      final data = jsonDecode(operation.data);
      return data is Map && data['status'] == DeliveryStatus.pickedUp.name;
    } on FormatException {
      return false;
    }
  }

  /// ESC-12 part B: a crop listing change refused for good (restricted
  /// farmer, active orders, app too old). Server wins, with the order rules:
  /// a refused `create` was never stored, so the local listing is removed; a
  /// refused delete is replaced by `GET /crops/{id}` unless another operation
  /// for it is still on its way; a 404 or 403, or a deleted row (FUP-149),
  /// removes the listing; any other failed read puts the version back for
  /// the next [pullCrops]. A removed listing takes its photo files with it
  /// (FUP-488).
  Future<void> _revertRejectedListing(SyncOperation operation) async {
    final listingId = operation.entityId;
    _lastCropPull = null;
    if (operation.action == 'create') {
      await _isar
          .writeTxn(() => _isar.cropListings.deleteByListingId(listingId));
      await _photoCleanup.afterRemoval([listingId]);
      return;
    }
    if (await _hasOpenUploads(operation.entityType, listingId)) return;

    final (:row, :gone) = await _readOwnRow('/crops/$listingId', 'crop');
    if (gone || (row != null && isDeletedCropRow(row))) {
      await _isar
          .writeTxn(() => _isar.cropListings.deleteByListingId(listingId));
      await _photoCleanup.afterRemoval([listingId]);
      return;
    }
    final restored = row == null ? null : _parseCrop(row);
    if (restored == null || restored.listingId != listingId) {
      await _restoreBaseVersion(operation);
      return;
    }
    await _isar.writeTxn(() async {
      // A change made while the read was in flight wins over the restore.
      if (await _hasOpenUploads(operation.entityType, listingId)) return;
      // No version guard: the local version is the refused optimistic one.
      await _isar.cropListings.putByListingId(restored);
    });
  }

  /// ESC-12 part B: a trip change refused for good (restricted trucker,
  /// booked orders, app too old), undone like a crop listing from
  /// `GET /trips/{id}` (404 also means cancelled there, so the trip is
  /// removed as it is from the trip pull).
  Future<void> _revertRejectedTrip(SyncOperation operation) async {
    final tripId = operation.entityId;
    _lastTripPull = null;
    _lastOwnTripPull = null;
    if (operation.action == 'create') {
      await _isar.writeTxn(() => _isar.trips.deleteByTripId(tripId));
      return;
    }
    if (await _hasOpenUploads(operation.entityType, tripId)) return;

    final (:row, :gone) = await _readOwnRow('/trips/$tripId', 'trip');
    if (gone) {
      await _isar.writeTxn(() => _isar.trips.deleteByTripId(tripId));
      return;
    }
    final restored = row == null ? null : _parseTrip(row);
    if (restored == null || restored.tripId != tripId) {
      await _restoreBaseVersion(operation);
      return;
    }
    await _isar.writeTxn(() async {
      // A change made while the read was in flight wins over the restore.
      if (await _hasOpenUploads(operation.entityType, tripId)) return;
      // No version guard: the local version is the refused optimistic one.
      await _isar.trips.putByTripId(restored);
    });
  }

  /// Read a refused crop listing or trip back for its owner: only a farmer
  /// sends crop operations and only a trucker trip operations, and each may
  /// read their own row. [envelopeKey] is the key `GET /crops/{id}`
  /// (`crop`) or `GET /trips/{id}` (`trip`) wraps the row in. `gone` is true
  /// when the server says the row does not exist or is not this user's (404,
  /// 403); `row` is null when the read failed otherwise (offline, 401, 5xx)
  /// or held nothing.
  Future<({Map<String, dynamic>? row, bool gone})> _readOwnRow(
    String path,
    String envelopeKey,
  ) async {
    try {
      final data = await _api.get<Map<String, dynamic>>(path);
      final envelope = data[envelopeKey];
      return (
        row: envelope is Map<String, dynamic> ? envelope : null,
        gone: false,
      );
    } on NotFoundException {
      return (row: null, gone: true);
    } on AuthException catch (e) {
      return (row: null, gone: e.statusCode == 403);
    } on Object {
      // Offline or a server error: the next pull decides.
      return (row: null, gone: false);
    }
  }

  Future<void> _deleteLocalOrder(String orderId) async {
    await _isar.writeTxn(() async {
      await _isar.orders.filter().orderIdEqualTo(orderId).deleteAll();
    });
  }

  /// Put the local order (or delivery, crop listing, trip) back on the lowest
  /// version any of its refused operations was based on, so a pull is not
  /// skipped by the "never regress" guard and the next change sends the
  /// version the server holds. Each optimistic write bumped the version by
  /// one, so two refused changes (pay, then cancel) leave the row two ahead
  /// of the server, and their rejections may come in different batches.
  /// No-op when a newer change is queued for it. With [backToPending]
  /// (FUP-672, [_serverHoldsPending]) a delivery the phone holds `pickedUp`
  /// or `inTransit` also goes back to `pending`, the status the server holds,
  /// without the pickup time, place and photo the scan stamped.
  Future<void> _restoreBaseVersion(
    SyncOperation operation, {
    bool backToPending = false,
  }) async {
    final ops = await _isar.syncOperations
        .filter()
        .entityTypeEqualTo(operation.entityType)
        .entityIdEqualTo(operation.entityId)
        .findAll();
    int? base;
    for (final op in ops.where(SyncQueue.isRejected)) {
      final version = _sentVersion(op);
      if (version != null && (base == null || version < base)) base = version;
    }
    if (base == null) return;
    final baseVersion = base;
    await _isar.writeTxn(() async {
      if (await _hasOpenUploads(operation.entityType, operation.entityId)) {
        return;
      }
      if (operation.entityType == 'delivery') {
        final local = await _isar.deliverys
            .filter()
            .deliveryIdEqualTo(operation.entityId)
            .findFirst();
        if (local == null) return;
        final undoPickup = backToPending &&
            (local.status == DeliveryStatus.pickedUp ||
                local.status == DeliveryStatus.inTransit);
        if (local.version <= baseVersion && !undoPickup) return;
        if (local.version > baseVersion) local.version = baseVersion;
        if (undoPickup) {
          // What the server's `pending` row holds: no pickup yet.
          local
            ..status = DeliveryStatus.pending
            ..pickedUpAt = null
            ..gpsPickup = null
            ..pickupPhotoRef = null;
        }
        await _isar.deliverys.put(local);
        return;
      }
      if (operation.entityType == 'crop_listing') {
        final local = await _isar.cropListings
            .filter()
            .listingIdEqualTo(operation.entityId)
            .findFirst();
        if (local == null || local.version <= baseVersion) return;
        local.version = baseVersion;
        await _isar.cropListings.put(local);
        return;
      }
      if (operation.entityType == 'trip') {
        final local = await _isar.trips
            .filter()
            .tripIdEqualTo(operation.entityId)
            .findFirst();
        if (local == null || local.version <= baseVersion) return;
        local.version = baseVersion;
        await _isar.trips.put(local);
        return;
      }
      final local = await _isar.orders
          .filter()
          .orderIdEqualTo(operation.entityId)
          .findFirst();
      if (local == null || local.version <= baseVersion) return;
      local.version = baseVersion;
      await _isar.orders.put(local);
    });
  }

  /// The pre-change version an update operation sent, if any.
  static int? _sentVersion(SyncOperation op) {
    try {
      final data = jsonDecode(op.data);
      return data is Map ? (data['version'] as num?)?.toInt() : null;
    } on FormatException {
      return null;
    }
  }

  /// FUP-546 review (sync-protocol.md 1.78.0): whether a rating the server
  /// refused as not delivered may still land, so the executor retries it and
  /// keeps it. True when this phone holds that its order is or is about to
  /// be delivered: a delivery of the order reads `delivered` (the buyer's
  /// confirm, saved here before the server has it), an operation of one of
  /// its deliveries is still on its way (a confirm the server held back), or
  /// the order reads delivered ([deliveredOrderStatuses]; the server's own
  /// order read right after the confirm is eventually consistent). Once a
  /// refused confirm went back to the server's delivery, none holds and the
  /// rating is removed.
  Future<bool> ratingAwaitsDelivery(SyncOperation operation) async {
    final orderId = _ratingOrderId(operation);
    if (orderId == null) return false;
    final order =
        await _isar.orders.filter().orderIdEqualTo(orderId).findFirst();
    if (order != null && deliveredOrderStatuses.contains(order.status)) {
      return true;
    }
    final deliveries =
        await _isar.deliverys.filter().orderIdEqualTo(orderId).findAll();
    for (final delivery in deliveries) {
      if (delivery.status == DeliveryStatus.delivered) return true;
      if (await _hasOpenUploads('delivery', delivery.deliveryId)) return true;
    }
    return false;
  }

  /// The order of a queued rating: its payload's `orderId`, else the
  /// `{orderId}:{rateeId}` id.
  static String? _ratingOrderId(SyncOperation operation) {
    try {
      final data = jsonDecode(operation.data);
      final orderId = data is Map ? data['orderId'] : null;
      if (orderId is String && orderId.isNotEmpty) return orderId;
    } on FormatException {
      // Fall back to the id.
    }
    final separator = operation.entityId.indexOf(':');
    return separator > 0 ? operation.entityId.substring(0, separator) : null;
  }

  /// Whether an operation for this entity is still on its way to the server
  /// (pending, syncing, or failed but retryable).
  Future<bool> _hasOpenUploads(String entityType, String entityId) async {
    final ops = await _isar.syncOperations
        .filter()
        .entityTypeEqualTo(entityType)
        .entityIdEqualTo(entityId)
        .not()
        .statusEqualTo(SyncStatus.synced)
        .findAll();
    return ops.any((op) => !SyncQueue.isRejected(op));
  }

  bool _isFresh(DateTime? last) =>
      last != null && _clock().difference(last) < _minRefreshInterval;

  /// Drop cached marketplace crops (other users' listings) so sold/withdrawn
  /// ones disappear from browse + matching — but NEVER delete:
  /// - the current user's own rows (FUP-498: [pullOwnCrops] removes the
  ///   farmer's own listings the server deleted), nor
  /// - any row that still has an un-synced local write queued (otherwise a
  ///   previous user's offline-created listing on a shared device could be
  ///   wiped before it ever reaches the server).
  /// Skipped entirely when the current user is unknown, to avoid an
  /// unscoped delete-everything.
  ///
  /// Returns the listing ids of the removed rows that held photo files of
  /// this phone (FUP-488: another user's listing made on a shared phone).
  Future<List<String>> _deleteStaleCrops(String? userId) async {
    if (userId == null) return const [];
    final protectedIds = await _entityIdsWithPendingUploads();
    if (protectedIds.isEmpty) {
      final withPhotos = await _isar.cropListings
          .filter()
          .not()
          .farmerIdEqualTo(userId)
          .and()
          .photosElement((photo) => photo.localPathIsNotNull())
          .listingIdProperty()
          .findAll();
      // Fast path: bulk-delete via the query without materialising rows.
      await _isar.cropListings
          .filter()
          .not()
          .farmerIdEqualTo(userId)
          .deleteAll();
      return withPhotos;
    }
    final stale = (await _isar.cropListings
            .filter()
            .not()
            .farmerIdEqualTo(userId)
            .findAll())
        .where((c) => !protectedIds.contains(c.listingId))
        .toList();
    await _isar.cropListings.deleteAll([for (final c in stale) c.id]);
    return [
      for (final c in stale)
        if (c.photos.any((photo) => photo.localPath != null)) c.listingId,
    ];
  }

  /// Carries the photo files this device took onto the server's copy of the
  /// same listings (crop-listing-api.md 1.6.0), so the farmer's own listing
  /// keeps showing them offline; see [mergeLocalPhotos]. Runs inside the
  /// pull's write.
  Future<void> _keepLocalPhotos(List<CropListing> crops) async {
    if (crops.isEmpty) return;
    final local = await _isar.cropListings
        .getAllByListingId(crops.map((c) => c.listingId).toList());
    for (var i = 0; i < crops.length; i++) {
      final mine = local[i];
      if (mine == null || mine.photos.isEmpty) continue;
      crops[i].photos = mergeLocalPhotos(crops[i].photos, mine.photos);
    }
  }

  Future<void> _deleteStaleTrips(String? userId) async {
    if (userId == null) return;
    final protectedIds = await _entityIdsWithPendingUploads();
    if (protectedIds.isEmpty) {
      await _isar.trips.filter().not().truckerIdEqualTo(userId).deleteAll();
      return;
    }
    final staleIds =
        (await _isar.trips.filter().not().truckerIdEqualTo(userId).findAll())
            .where((t) => !protectedIds.contains(t.tripId))
            .map((t) => t.id)
            .toList();
    await _isar.trips.deleteAll(staleIds);
  }

  /// entityIds of local writes not yet confirmed synced to the server
  /// (pending / syncing / failed). These must survive a marketplace refresh.
  /// Operations the server rejected for good never get there, so they do not
  /// protect their row: a pull may overwrite it with the server's view.
  /// [ref] when it is a photo file on this phone (an absolute path), else
  /// null: a server key always comes from the server's own row.
  static String? _localPhotoPath(String? ref) =>
      ref != null && ref.startsWith('/') ? ref : null;

  /// ESC-36 (FUP-336): the server refused a drop-off check-in
  /// `CHECKIN_PHOTO_REQUIRED`, or (FUP-373) the arrival photo's own
  /// `delivery_photo` for good, so the arrival photo this phone kept for
  /// [deliveryId] never reached it. The phone forgets that file's path, so the
  /// next "Arrived at drop-off" takes a new photo instead of counting on one
  /// the server will never get. With [onlyPath] (the refused operation's own
  /// file), any other kept path stays. A server key stays.
  Future<void> _forgetArrivalPhoto(
    String deliveryId, {
    String? onlyPath,
  }) async {
    await _isar.writeTxn(() async {
      final delivery = await _isar.deliverys
          .filter()
          .deliveryIdEqualTo(deliveryId)
          .findFirst();
      final kept = _localPhotoPath(delivery?.arrivalPhotoRef);
      if (delivery == null ||
          kept == null ||
          (onlyPath != null && kept != onlyPath)) {
        return;
      }
      delivery.arrivalPhotoRef = null;
      await _isar.deliverys.put(delivery);
    });
  }

  /// The phone's file of a queued `delivery_photo` (its never-sent
  /// `_localPath`), or null.
  static String? _photoOperationPath(String data) {
    try {
      final decoded = jsonDecode(data);
      final path = decoded is Map ? decoded[deliveryPhotoLocalPathKey] : null;
      return path is String && path.isNotEmpty ? path : null;
    } on FormatException {
      return null;
    }
  }

  Future<Set<String>> _entityIdsWithPendingUploads() async {
    final ops = await _isar.syncOperations
        .filter()
        .not()
        .statusEqualTo(SyncStatus.synced)
        .findAll();
    return ops
        .where((op) => !SyncQueue.isRejected(op))
        .map((op) => op.entityId)
        .toSet();
  }

  Future<String?> _currentUserId() async {
    final getter = _getCurrentUserId;
    if (getter == null) return null;
    try {
      return await getter();
    } on Object {
      return null;
    }
  }

  /// Every listing on the market, and the ids of the deleted rows among them
  /// (FUP-149: the server leaves them out of its lists since crop-listing-api
  /// 1.10.0, so this only guards against a server that still sends one).
  Future<(List<CropListing>, List<String>)> _fetchCrops() async {
    final results = <CropListing>[];
    final deletedIds = <String>[];
    String? nextToken;
    do {
      final params = <String, dynamic>{'status': 'available', 'limit': '50'};
      if (nextToken != null) params['nextToken'] = nextToken;
      final data = await _api.get<Map<String, dynamic>>(
        '/crops',
        queryParameters: params,
      );
      final items = data['crops'] as List<dynamic>? ??
          data['items'] as List<dynamic>? ??
          const <dynamic>[];
      for (final item in items) {
        final row = item as Map<String, dynamic>;
        final crop = _parseCrop(row);
        if (!isDeletedCropRow(row)) {
          results.add(crop);
        } else if (crop.listingId.isNotEmpty) {
          deletedIds.add(crop.listingId);
        }
      }
      nextToken = data['nextToken'] as String?;
    } while (nextToken != null);
    return (results, deletedIds);
  }

  /// FUP-498: the farmer's own listings the server lists
  /// (`GET /crops?farmerId=`, no `status`: every own listing but the deleted
  /// ones, crop-listing-api 1.9.0, so `reserved` and `sold` come too), read
  /// to the last page: the rows to store (BUG-31) and the ids listed. A
  /// deleted row a server still sends is in neither (FUP-149). A row that
  /// names another farmer counts as listed but is never stored. Errors
  /// propagate.
  Future<(List<CropListing>, Set<String>)> _fetchOwnCrops(
    String farmerId,
  ) async {
    final rows = <CropListing>[];
    final ids = <String>{};
    String? nextToken;
    do {
      final params = <String, dynamic>{'farmerId': farmerId, 'limit': '50'};
      if (nextToken != null) params['nextToken'] = nextToken;
      final data = await _api.get<Map<String, dynamic>>(
        '/crops',
        queryParameters: params,
      );
      final items = data['crops'] as List<dynamic>? ??
          data['items'] as List<dynamic>? ??
          const <dynamic>[];
      for (final item in items) {
        final row = item as Map<String, dynamic>;
        if (isDeletedCropRow(row)) continue;
        final listing = _parseCrop(row);
        if (listing.listingId.isEmpty || !ids.add(listing.listingId)) continue;
        if (listing.farmerId == farmerId) rows.add(listing);
      }
      nextToken = data['nextToken'] as String?;
    } while (nextToken != null && nextToken.isNotEmpty);
    return (rows, ids);
  }

  /// Every open trip, and the order lead the server reported (FUP-122, the
  /// first page's; null when it sent none).
  Future<(List<Trip>, int?)> _fetchTrips() async {
    final results = <Trip>[];
    int? orderLeadHours;
    var firstPage = true;
    String? nextToken;
    do {
      final params = <String, dynamic>{'status': 'open', 'limit': '50'};
      if (nextToken != null) params['nextToken'] = nextToken;
      final data = await _api.get<Map<String, dynamic>>(
        '/trips',
        queryParameters: params,
      );
      if (firstPage) {
        orderLeadHours = orderLeadHoursFromWire(data);
        firstPage = false;
      }
      final items = data['trips'] as List<dynamic>? ??
          data['items'] as List<dynamic>? ??
          const <dynamic>[];
      for (final item in items) {
        results.add(_parseTrip(item as Map<String, dynamic>));
      }
      nextToken = data['nextToken'] as String?;
    } while (nextToken != null);
    return (results, orderLeadHours);
  }

  /// One page of the trucker's own trips for [_pullOwnTrips], and the token
  /// of the next page (null or empty after the last).
  Future<(List<Trip>, String?)> _fetchOwnTripPage(
    String truckerId,
    String? nextToken,
  ) async {
    final params = <String, dynamic>{'truckerId': truckerId, 'limit': '50'};
    if (nextToken != null) params['nextToken'] = nextToken;
    final data = await _api.get<Map<String, dynamic>>(
      '/trips',
      queryParameters: params,
    );
    final items = data['trips'] as List<dynamic>? ??
        data['items'] as List<dynamic>? ??
        const <dynamic>[];
    return (
      [for (final item in items) _parseTrip(item as Map<String, dynamic>)],
      data['nextToken'] as String?,
    );
  }

  /// FUP-385: whether the own-trip pull has read enough once [page] is in.
  /// The server lists a trucker's trips newest created first
  /// (trip-listing-api 2.9.0), so the pages left hold only trips created
  /// before [page]'s last one. They can stay unread when that last trip is
  /// one this phone already holds as delivered (it read past it before),
  /// with a departure more than [_ownTripSettledAge] before [now], and no
  /// [stored] trip the server may still move was created before it and is
  /// missing from [listed]. The server may still move a trip the phone holds
  /// as `matched` or `inTransit`, whatever its departure (a start, the
  /// delivered move, an admin's judgement), and an `open` or `cancelled` one
  /// departing within that window or later (a booking, the close of a trip
  /// that left, an admin's re-open, trip-listing-api 2.7.0).
  static bool _ownTripPagingDone(
    List<Trip> page,
    List<Trip> listed,
    List<Trip> stored,
    DateTime now,
  ) {
    if (page.isEmpty) return false;
    final last = page.last;
    final cutoff = now.subtract(_ownTripSettledAge);
    final known = stored.where((t) => t.tripId == last.tripId).firstOrNull;
    if (last.status != TripStatus.delivered ||
        known?.status != TripStatus.delivered ||
        !last.departureDate.isBefore(cutoff)) {
      return false;
    }
    final listedIds = {for (final t in listed) t.tripId};
    bool mayMove(Trip t) => switch (t.status) {
          TripStatus.matched || TripStatus.inTransit => true,
          TripStatus.open ||
          TripStatus.cancelled =>
            !t.departureDate.isBefore(cutoff),
          TripStatus.delivered => false,
        };
    return !stored.any(
      (t) =>
          mayMove(t) &&
          t.createdAt.isBefore(last.createdAt) &&
          !listedIds.contains(t.tripId),
    );
  }

  CropListing _parseCrop(Map<String, dynamic> m) {
    return CropListing()
      // API uses "cropId"; sync-created listings echo "listingId".
      ..listingId = m['listingId'] as String? ?? m['cropId'] as String? ?? ''
      ..farmerId = m['farmerId'] as String? ?? ''
      ..farmerName = m['farmerName'] as String? ?? ''
      ..farmerPhone = m['farmerPhone'] as String? ?? ''
      ..cropType = m['cropType'] as String? ?? ''
      // See class doc: the number is quintals regardless of the key name.
      ..quantity = (m['quantity'] as num?)?.toDouble() ??
          (m['quantityKg'] as num?)?.toDouble() ??
          0
      ..pricePerKg = (m['pricePerKg'] as num?)?.toDouble() ?? 0
      ..location = (LatLng()
        ..latitude = (m['latitude'] as num?)?.toDouble() ?? 0
        ..longitude = (m['longitude'] as num?)?.toDouble() ?? 0)
      ..locationName =
          m['locationName'] as String? ?? m['woreda'] as String? ?? ''
      ..description = m['description'] as String? ?? ''
      ..readOwnerReputation(m)
      ..audioNoteRef = m['audioNoteRef'] as String?
      ..photos = parseCropPhotos(m['photos'])
      ..status = _parseListingStatus(m['status'] as String?)
      ..createdAt =
          DateTime.tryParse(m['createdAt'] as String? ?? '') ?? DateTime.now()
      ..updatedAt =
          DateTime.tryParse(m['updatedAt'] as String? ?? '') ?? DateTime.now()
      ..version = (m['version'] as num?)?.toInt() ?? 1;
  }

  ListingStatus _parseListingStatus(String? s) {
    // Server browse status is "available"; the app's active state is "active".
    if (s == 'available') return ListingStatus.active;
    return ListingStatus.values.firstWhere(
      (e) => e.name == s,
      orElse: () => ListingStatus.active,
    );
  }

  Trip _parseTrip(Map<String, dynamic> m) {
    return Trip()
      ..tripId = m['tripId'] as String? ?? ''
      ..truckerId = m['truckerId'] as String? ?? ''
      ..truckerName = m['truckerName'] as String? ?? ''
      ..truckerPhone = m['truckerPhone'] as String? ?? ''
      ..vehiclePlate = m['vehiclePlate'] as String?
      ..vehicleDescription = m['vehicleDescription'] as String?
      ..fromWoreda = m['fromWoreda'] as String? ?? ''
      ..toWoreda = m['toWoreda'] as String? ?? ''
      ..departureDate =
          DateTime.tryParse(m['departureDate'] as String? ?? '') ??
              DateTime.now()
      ..capacity = (m['capacity'] as num?)?.toDouble() ?? 0
      ..pricePerQuintal = (m['pricePerQuintal'] as num?)?.toDouble() ?? 0
      ..bookedQuintals = quintalsFromWire(m['bookedQuintals'])
      ..remainingQuintals = quintalsFromWire(m['remainingQuintals'])
      ..readOwnerReputation(m)
      ..status = TripStatus.values.firstWhere(
        (e) => e.name == (m['status'] as String? ?? 'open'),
        orElse: () => TripStatus.open,
      )
      ..matchedListings = (m['matchedListings'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          <String>[]
      ..createdAt =
          DateTime.tryParse(m['createdAt'] as String? ?? '') ?? DateTime.now()
      ..updatedAt =
          DateTime.tryParse(m['updatedAt'] as String? ?? '') ?? DateTime.now()
      ..version = (m['version'] as num?)?.toInt() ?? 1;
  }

  Future<List<Delivery>> _fetchDeliveries(String userId) async {
    // Query every party scope and merge: a farmer is not the ParticipantIndex
    // key (that is the buyer) and never authors the delivery, so they only
    // appear under ?farmerId=; a buyer appears under ?mine=true; a trucker under
    // ?truckerId= (TruckerIdCreatedAtIndex, SIM-16). Merging by deliveryId
    // returns the caller's deliveries whichever party they are, without this
    // layer needing to know the role. The scopes stay explicit rather than
    // relying on the server's role default so the pull also works against a
    // lagging deployment.
    final byId = <String, Delivery>{};
    for (final scope in <Map<String, dynamic>>[
      {'farmerId': userId},
      {'mine': 'true'},
      {'truckerId': userId},
    ]) {
      String? nextToken;
      do {
        final params = <String, dynamic>{...scope, 'limit': '50'};
        if (nextToken != null) params['nextToken'] = nextToken;
        final data = await _api.get<Map<String, dynamic>>(
          '/deliveries',
          queryParameters: params,
        );
        final items = data['deliveries'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const <dynamic>[];
        for (final item in items) {
          final d = _parseDelivery(item as Map<String, dynamic>);
          if (d.deliveryId.isNotEmpty) byId[d.deliveryId] = d;
        }
        nextToken = data['nextToken'] as String?;
      } while (nextToken != null);
    }
    return byId.values.toList();
  }

  Delivery _parseDelivery(Map<String, dynamic> m) {
    final d = Delivery()
      ..deliveryId = m['deliveryId'] as String? ?? ''
      ..tripId = m['tripId'] as String? ?? ''
      ..listingId = m['listingId'] as String? ?? ''
      ..farmerId = m['farmerId'] as String? ?? ''
      ..farmerName = m['farmerName'] as String? ?? ''
      ..truckerId = m['truckerId'] as String? ?? ''
      ..truckerName = m['truckerName'] as String? ?? ''
      ..buyerId = m['buyerId'] as String? ?? ''
      ..buyerName = m['buyerName'] as String? ?? ''
      ..qrToken = m['qrToken'] as String? ?? ''
      ..orderId = m['orderId'] as String?
      // Without it a pulled self-pickup row turns back into a trucker
      // delivery: the buyer's scan button and the pending-to-delivered
      // confirmation both key on it.
      ..deliveryType = m['deliveryType'] as String?
      ..qrNonce = m['qrNonce'] as String?
      ..cropType = m['cropType'] as String?
      ..quantity = (m['quantity'] as num?)?.toDouble()
      ..pickupPlace = m['pickupPlace'] as String?
      ..pickupPlannedAt = _tryParseUtc(m['pickupPlannedAt'] as String?)
      ..status = _parseDeliveryStatus(m['status'] as String?)
      ..pickupPhotoRef = m['pickupPhotoRef'] as String?
      ..dropoffPhotoRef = m['dropoffPhotoRef'] as String?
      // ESC-36 (FUP-336): the trucker's arrival photo and the system's
      // confirm for a silent buyer.
      ..arrivalPhotoRef = m['arrivalPhotoRef'] as String?
      ..autoConfirmedAt = _tryParseUtc(m['autoConfirmedAt'] as String?)
      ..disputeReason = m['disputeReason'] as String?
      ..pickedUpAt = _tryParseUtc(m['pickedUpAt'] as String?)
      ..confirmedAt = _tryParseUtc(m['confirmedAt'] as String?)
      ..createdAt =
          _tryParseUtc(m['createdAt'] as String?) ?? DateTime.now().toUtc()
      ..updatedAt =
          _tryParseUtc(m['updatedAt'] as String?) ?? DateTime.now().toUtc()
      ..version = (m['version'] as num?)?.toInt() ?? 1;

    final gp = m['gpsPickup'];
    if (gp is Map<String, dynamic>) {
      d.gpsPickup = LatLng()
        ..latitude = (gp['latitude'] as num?)?.toDouble() ?? 0
        ..longitude = (gp['longitude'] as num?)?.toDouble() ?? 0;
    }
    final gd = m['gpsDropoff'];
    if (gd is Map<String, dynamic>) {
      d.gpsDropoff = LatLng()
        ..latitude = (gd['latitude'] as num?)?.toDouble() ?? 0
        ..longitude = (gd['longitude'] as num?)?.toDouble() ?? 0;
    }
    return d;
  }

  DeliveryStatus _parseDeliveryStatus(String? s) {
    return DeliveryStatus.values.firstWhere(
      (e) => e.name == s,
      orElse: () => DeliveryStatus.pending,
    );
  }

  /// Fetch the user's orders scoped by their role. A user holds a single role,
  /// so one query suffices (farmer→farmerId, buyer→buyerId, trucker→truckerId);
  /// when the role is unknown, fetch all three and union by orderId.
  Future<List<Order>> _fetchOrders(String userId, String? role) async {
    final fields = switch (role) {
      'farmer' => const ['farmerId'],
      'buyer' => const ['buyerId'],
      'trucker' => const ['truckerId'],
      _ => const ['buyerId', 'farmerId', 'truckerId'],
    };
    final byId = <String, Order>{};
    for (final field in fields) {
      String? nextToken;
      do {
        final params = <String, dynamic>{field: userId, 'limit': '50'};
        if (nextToken != null) params['nextToken'] = nextToken;
        final data = await _api.get<Map<String, dynamic>>(
          '/orders',
          queryParameters: params,
        );
        final items = data['orders'] as List<dynamic>? ??
            data['items'] as List<dynamic>? ??
            const <dynamic>[];
        for (final item in items) {
          final o = _parseOrder(item as Map<String, dynamic>);
          if (o.orderId.isNotEmpty) byId[o.orderId] = o;
        }
        nextToken = data['nextToken'] as String?;
      } while (nextToken != null);
    }
    return byId.values.toList();
  }

  Order _parseOrder(Map<String, dynamic> m) {
    final order = Order()
      ..orderId = m['orderId'] as String? ?? ''
      ..listingId = m['listingId'] as String? ?? ''
      ..buyerId = m['buyerId'] as String? ?? ''
      ..farmerId = m['farmerId'] as String? ?? ''
      ..buyerName = m['buyerName'] as String? ?? ''
      ..farmerName = m['farmerName'] as String? ?? ''
      ..cropType = m['cropType'] as String? ?? ''
      ..quantity = (m['quantity'] as num?)?.toDouble() ?? 0
      ..pricePerUnit = (m['pricePerUnit'] as num?)?.toDouble() ?? 0
      ..totalPrice = (m['totalPrice'] as num?)?.toDouble() ?? 0
      ..status = _parseOrderStatus(m['status'] as String?)
      ..createdAt =
          DateTime.tryParse(m['createdAt'] as String? ?? '') ?? DateTime.now()
      ..respondedAt = DateTime.tryParse(m['respondedAt'] as String? ?? '')
      ..rejectionReason = m['rejectionReason'] as String?
      ..version = (m['version'] as num?)?.toInt() ?? 1
      ..tripId = m['tripId'] as String?
      ..truckerId = m['truckerId'] as String?
      ..truckerName = m['truckerName'] as String?
      ..cropCost = (m['cropCost'] as num?)?.toDouble()
      ..transportCost = (m['transportCost'] as num?)?.toDouble()
      ..commissionRate = (m['commissionRate'] as num?)?.toDouble()
      ..commissionAmount = (m['commissionAmount'] as num?)?.toDouble()
      ..orderTotal = (m['orderTotal'] as num?)?.toDouble()
      ..paymentMethod = m['paymentMethod'] as String?
      ..cbeTransactionId = m['cbeTransactionId'] as String?
      ..paymentVerifiedAt =
          DateTime.tryParse(m['paymentVerifiedAt'] as String? ?? '')
      ..cancelledAt = DateTime.tryParse(m['cancelledAt'] as String? ?? '')
      ..cancelReason = m['cancelReason'] as String?
      ..updatedAt = DateTime.tryParse(m['updatedAt'] as String? ?? '')
      ..pickupDeadlineAt =
          DateTime.tryParse(m['pickupDeadlineAt'] as String? ?? '')?.toUtc()
      // ESC-48: contact flag and the parties' phones (open orders only).
      ..contactOpen = m['contactOpen'] as bool?
      ..buyerPhone = m['buyerPhone'] as String?
      ..farmerPhone = m['farmerPhone'] as String?
      ..truckerPhone = m['truckerPhone'] as String?;
    // ESC-15: who has answered and until when.
    applyOrderCommitmentFields(order, m);
    return order;
  }

  OrderStatus _parseOrderStatus(String? s) {
    // Server sends order status in snake_case; map it back to the camelCase enum.
    // A status this build does not know is `unknown` (shown as "Updating").
    final name = s == null ? null : orderStatusFromWire(s);
    return OrderStatus.values.firstWhere(
      (e) => e.name == name,
      orElse: () => OrderStatus.unknown,
    );
  }

  DateTime? _tryParseUtc(String? s) {
    if (s == null || s.isEmpty) return null;
    return DateTime.tryParse(s)?.toUtc();
  }
}
