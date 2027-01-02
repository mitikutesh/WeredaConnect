import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:wereda_connect/core/auth/session_signals.dart';
import 'package:wereda_connect/core/models/sync_operation.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/core/sync/conflict_resolver.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/sync/delivery_photo_rules.dart';
import 'package:wereda_connect/core/sync/handoff_check_in_rules.dart';
import 'package:wereda_connect/core/sync/listing_report_rules.dart';
import 'package:wereda_connect/core/sync/location_ping_rules.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/core/sync/user_block_rules.dart';
import 'package:wereda_connect/features/conflict_resolution/data/models/conflict_event.dart';
import 'package:wereda_connect/features/conflict_resolution/data/services/conflict_notification_service.dart';

/// Callback for handling sync conflicts.
///
/// When the server reports a version conflict (client was behind),
/// this callback is invoked with the conflicting operation and the
/// server's authoritative data. The default behavior when no handler
/// is provided is "server wins" — the operation is marked as synced.
///
/// Parameters:
/// - [operation]: The local sync operation that conflicted
/// - [serverData]: The server's current entity data
/// - [serverVersion]: The server's current entity version
typedef ConflictHandler = Future<void> Function(
  SyncOperation operation,
  Map<String, dynamic> serverData,
  int serverVersion,
);

/// Callback that returns the currently authenticated user's ID.
///
/// Used by [SyncExecutor] to filter sync operations per user,
/// preventing User A's offline ops from being sent with User B's token
/// on shared devices.
typedef GetCurrentUserIdCallback = Future<String?> Function();

/// Called when the server's KYC gate rejected an operation
/// (`ORDER_KYC_REQUIRED: ...`), so the caller can undo the optimistic local
/// change (e.g. put the order back to `accepted`).
typedef KycRejectionHandler = Future<void> Function(
  SyncOperation operation,
  String message,
);

/// Called once per entity when the server refused an operation for good and
/// the local change must be undone: any `ORDER_*` rejection but
/// `ORDER_KYC_REQUIRED`, any other permanent rejection of an order
/// operation (sync-protocol.md 1.10.0), a delivery cancel refused after
/// pickup (1.11.0), and a crop listing or trip change refused by reputation,
/// bookings, active orders or the minimum app version (1.17.0). [message] is
/// the server message, or empty when the whole batch was refused (HTTP
/// 400/422).
typedef PermanentRejectionHandler = Future<void> Function(
  SyncOperation operation,
  String message,
);

/// Called once per trip when the server refused a check-in with
/// `LOCATION_SHARING_ENDED` (every delivery of the trip left the road before
/// it was captured): the phone stops sharing for that trip (LT-08).
typedef LocationSharingEndedHandler = Future<void> Function(String tripId);

/// Called when the server refused a delivery's pickup (`pickedUp`) for good,
/// with the delivery id: the check-ins of its trip would otherwise wait as
/// `deferred` for 7 days (LT-08).
typedef PickupRejectedHandler = Future<void> Function(String deliveryId);

/// Readies an operation just before it is sent and answers whether it can
/// go. False keeps it pending, without using a retry, for the next sync run;
/// the operations queued behind it for the same entity wait with it. Used to
/// upload a crop listing's photos before its create (crop-listing-api.md
/// 1.6.0, `CropPhotoSyncPreflight`).
typedef OperationPreflight = Future<bool> Function(SyncOperation operation);

/// Called after the server applied an operation (`success` or `duplicate`).
/// Used to delete a handoff photo's file once it is attached (FRD-12,
/// `DeliveryPhotoSyncPreflight.onSynced`).
typedef OperationSyncedHandler = Future<void> Function(
  SyncOperation operation,
);

/// Asked about an operation the server answered with an error, before the
/// queue settles it: true when the handler readied the operation to go once
/// more, which keeps it pending without using a retry. Used to upload a
/// handoff photo again whose upload expired before its attach (FUP-406,
/// `DeliveryPhotoSyncPreflight.uploadAgainIfMissing`).
typedef RefusalRecovery = Future<bool> Function(
  SyncOperation operation,
  String message,
);

/// Asked about a rating the server refused as not delivered (FUP-546,
/// sync-protocol.md 1.78.0): true while the phone holds that the order is or
/// is about to be delivered (its delivery shows delivered, an operation of
/// its delivery still waits, or the order reads delivered), so the rating is
/// retried and kept instead of removed
/// (`IsarMarketplaceSync.ratingAwaitsDelivery`).
typedef RatingDeliveryCheck = Future<bool> Function(SyncOperation operation);

/// The operation data the server gets. Keys the client keeps for itself
/// (prefixed `_`, such as the order status a refused payment goes back to)
/// are left out: the server refuses unknown fields.
///
/// FUP-08: a `delivery` operation queued by a build before SIM-60 may carry
/// a photo file path in `pickupPhotoRef` or `dropoffPhotoRef`. The server
/// refuses any value there that is not this delivery's upload key
/// (`DELIVERY_INVALID_FIELD`, retried without end) and drops a valid key
/// unwritten (`sync-protocol.md` 1.39.0), so such a value is left out and the
/// rest of the operation goes through.
Object? wireOperationData(
  String data, {
  String? entityType,
  String? entityId,
}) {
  final decoded = jsonDecode(data);
  if (decoded is Map<String, dynamic>) {
    decoded.removeWhere((key, _) => key.startsWith('_'));
    if (entityType == 'delivery' && entityId != null) {
      for (final field in deliveryOpPhotoRefFields) {
        if (decoded.containsKey(field) &&
            !isDeliveryPhotoKeyOf(decoded[field], entityId)) {
          decoded.remove(field);
        }
      }
    }
  }
  return decoded;
}

/// Status of a sync batch execution.
enum SyncBatchStatus {
  /// All operations in the batch succeeded or resolved conflicts.
  success,

  /// Some operations succeeded, some failed.
  partial,

  /// No pending operations in the queue.
  empty,

  /// Sync was skipped because another sync is already in progress.
  skipped,

  /// No internet access detected (health check failed).
  noInternet,

  /// Network error during sync (timeout, connection error).
  networkError,

  /// Authentication error (token refresh also failed).
  authError,

  /// Rate limited by server (429).
  rateLimited,

  /// Unknown or unrecoverable error.
  error,

  /// The server refused the batch because the account is being or has been
  /// deleted (`410 ACCOUNT_004`). Nothing was applied and nothing is retried.
  accountDeleted,
}

/// Result of processing a sync batch.
///
/// Tracks how many operations succeeded, conflicted (resolved), or
/// failed within a batch. The [status] field provides a high-level
/// summary for UI display.
class SyncBatchResult {
  final int total;
  final int succeeded;
  final int conflicted;
  final int failed;

  /// Operations the server could not verify YET (status `deferred`) — e.g. a
  /// delivery pickup/confirm whose QR secret hasn't synced up. Re-queued without
  /// burning a retry; NOT counted as a failure (so no backoff / failure UI).
  /// Also counts operations other than order commands held for an app update
  /// (`APP_UPDATE_REQUIRED`, sync-protocol.md 1.17.0).
  final int deferred;

  /// Operations the server refused until the user re-authenticates
  /// (`AUTH_040` step-up). Kept pending without burning a retry and NOT
  /// counted as failures; they go again after the step-up completes.
  final int stepUpRequired;
  final SyncBatchStatus status;
  final String? errorMessage;

  /// Per-operation error messages from server fraud checks or other rejections.
  /// Maps operationId → error message string (e.g. "FRAUD_DUPLICATE_LISTING: ...").
  final Map<String, String> operationErrors;

  const SyncBatchResult({
    this.total = 0,
    this.succeeded = 0,
    this.conflicted = 0,
    this.failed = 0,
    this.deferred = 0,
    this.stepUpRequired = 0,
    this.status = SyncBatchStatus.success,
    this.errorMessage,
    this.operationErrors = const {},
  });

  const SyncBatchResult.empty()
      : total = 0,
        succeeded = 0,
        conflicted = 0,
        failed = 0,
        deferred = 0,
        stepUpRequired = 0,
        status = SyncBatchStatus.empty,
        errorMessage = null,
        operationErrors = const {};

  const SyncBatchResult.skipped()
      : total = 0,
        succeeded = 0,
        conflicted = 0,
        failed = 0,
        deferred = 0,
        stepUpRequired = 0,
        status = SyncBatchStatus.skipped,
        errorMessage = null,
        operationErrors = const {};

  const SyncBatchResult.noInternet()
      : total = 0,
        succeeded = 0,
        conflicted = 0,
        failed = 0,
        deferred = 0,
        stepUpRequired = 0,
        status = SyncBatchStatus.noInternet,
        errorMessage = null,
        operationErrors = const {};

  /// Whether any operations in the batch failed or the batch itself errored.
  bool get hasErrors =>
      failed > 0 ||
      status == SyncBatchStatus.networkError ||
      status == SyncBatchStatus.authError ||
      status == SyncBatchStatus.rateLimited ||
      status == SyncBatchStatus.error;

  /// Whether all operations in the batch were processed (success or conflict resolved).
  bool get allSucceeded => total > 0 && succeeded + conflicted == total;

  /// Merge two batch results for aggregation across multiple batches.
  SyncBatchResult merge(SyncBatchResult other) {
    if (status == SyncBatchStatus.empty ||
        status == SyncBatchStatus.skipped ||
        status == SyncBatchStatus.noInternet) {
      return other;
    }
    if (other.status == SyncBatchStatus.empty) return this;

    final newTotal = total + other.total;
    final newSucceeded = succeeded + other.succeeded;
    final newConflicted = conflicted + other.conflicted;
    final newFailed = failed + other.failed;
    final newDeferred = deferred + other.deferred;

    return SyncBatchResult(
      total: newTotal,
      succeeded: newSucceeded,
      conflicted: newConflicted,
      failed: newFailed,
      deferred: newDeferred,
      stepUpRequired: stepUpRequired + other.stepUpRequired,
      // FUP-107: accountDeleted is terminal (410 ACCOUNT_004); a preceding successful
      // batch must not downgrade it to success/partial, or syncNow's aggregated status
      // hides it.
      status: (status == SyncBatchStatus.accountDeleted ||
              other.status == SyncBatchStatus.accountDeleted)
          ? SyncBatchStatus.accountDeleted
          : newFailed > 0
              ? SyncBatchStatus.partial
              : SyncBatchStatus.success,
      errorMessage: other.errorMessage ?? errorMessage,
      operationErrors: {...operationErrors, ...other.operationErrors},
    );
  }

  /// This result with [count] more operations held back before sending (an
  /// [OperationPreflight] answered "not yet"): counted as deferred, the
  /// status unchanged.
  SyncBatchResult withHeldBack(int count) => SyncBatchResult(
        total: total + count,
        succeeded: succeeded,
        conflicted: conflicted,
        failed: failed,
        deferred: deferred + count,
        stepUpRequired: stepUpRequired,
        status: status,
        errorMessage: errorMessage,
        operationErrors: operationErrors,
      );

  @override
  String toString() => 'SyncBatchResult(status: $status, total: $total, '
      'succeeded: $succeeded, conflicted: $conflicted, failed: $failed, '
      'stepUpRequired: $stepUpRequired)';
}

/// Orchestrates syncing queued operations to the server.
///
/// The SyncExecutor is the core of the offline-first sync engine.
/// It listens to connectivity changes via [ConnectivityMonitor] and
/// processes the [SyncQueue] when internet access is available.
///
/// Architecture:
/// 1. [ConnectivityMonitor] detects connectivity change
/// 2. SyncExecutor verifies actual internet access (health check)
/// 3. Fetches up to [batchSize] pending operations from [SyncQueue]
/// 4. Sends batch POST /sync to server (per `specs/contracts/sync-protocol.md`)
/// 5. Processes per-operation results (success, conflict, error)
/// 6. Updates queue status accordingly
///
/// Error handling per operation result:
/// - `success` → mark synced, remove from queue
/// - `conflict` → invoke [ConflictHandler] (server wins default), mark synced
/// - `duplicate` → already processed, mark synced
/// - `error` with `AUTH_040` / `AUTH_041` (step-up) → keep pending, ask the
///   UI for the password or a Fayda login, retry after
///   [SecurityEvents.stepUpCompleted]; the operation is named as the
///   step-up's holder, and let go once it got any other answer or left the
///   queue (FUP-24)
/// - `error` with `ORDER_KYC_REQUIRED` → reject, undo the local change via
///   [KycRejectionHandler], ask the UI to offer Fayda verification
/// - `error` with any other `ORDER_*` code, `FRAUD_*`, `SYNC_VALIDATION`,
///   `DELIVERY_ORDER_REQUIRED`, `DELIVERY_CANCEL_NOT_ALLOWED`,
///   `DELIVERY_DISPUTE_REFUSED`, `DELIVERY_DISPUTE_EXPIRED`,
///   `MESSAGE_CONTACT_LOCKED`, `REPUTATION_RESTRICTED`, `TRIP_HAS_BOOKINGS`,
///   `TRIP_CAPACITY_EXCEEDED`, `CROP_HAS_ACTIVE_ORDERS`,
///   `DELIVERY_NONCE_MISSING`, `DELIVERY_GPS_PROXIMITY` (FUP-439), any
///   `*_UNAUTHORIZED` but a role gate, a rating of another user's order, a
///   changed immutable field, or
///   `APP_UPDATE_REQUIRED` on an order → reject (never retried) and explain through a
///   [SyncOperationRejected] event; a refused order change, delivery cancel,
///   dispute or handoff, and a crop listing or trip change refused by one of
///   the codes that say what the server holds, is first undone via
///   [PermanentRejectionHandler]
/// - `error` with `APP_UPDATE_REQUIRED` on anything but an order → keep it
///   pending without burning a retry and never undo it (the updated build
///   sends the same payload), explain it once, and do not send it, or the
///   operations queued behind it for the same entity, again while this
///   executor lives (an app update or restart starts a new one)
/// - `error` with a `LOCATION_*` code (a check-in, LT-08) → reject, never
///   retried and never announced; `LOCATION_SHARING_ENDED` also stops
///   sharing for the trip ([LocationSharingEndedHandler]).
///   `LOCATION_NOT_ACTIVE` comes as `deferred` and is re-queued like any
///   deferral
/// - `error` with a `CHECKIN_*` code on an arrival check-in (ESC-34,
///   FUP-285), or the unsupported-entity answer a server with
///   `pickupClassification` off gives it → reject, never retried, undo
///   through [PermanentRejectionHandler] (which reads the order again) and
///   announce
/// - `error` with `CROP_VALIDATION` or `TRIP_VALIDATION` (FUP-74), or
///   `DELIVERY_VALIDATION` (FUP-553), but the profile texts an older server
///   still sends under them → reject, never retried, not undone, announced
/// - `error` with `ORDER_PROFILE_UNAVAILABLE` or `ORDER_PROFILE_INCOMPLETE`
///   (FUP-553), or the same texts under an older server's `ORDER_VALIDATION`
///   → mark failed and retry like an unnamed code: the local order is kept
/// - `error` with a `*_PROFILE_INCOMPLETE` code (FUP-570) → retried the same
///   way, and announced once per entity while the app runs, when the
///   operation's last retry is spent; a profile edit that saves a name then
///   puts the failed operations back ([SyncQueue.retryFailed])
/// - `error` with `USER_PROFILE_VALIDATION` or `AUTH_027` on a profile edit
///   (`user`, FUP-315) → reject, never retried, undo through
///   [PermanentRejectionHandler] (the server's profile goes back on the
///   phone) and announce
/// - `error` with `RATING_FORBIDDEN` (FUP-546) → reject, never retried,
///   remove the local rating through [PermanentRejectionHandler] and announce;
///   but the not-delivered text while [RatingDeliveryCheck] says the order is
///   or is about to be delivered → mark failed and retry, the rating kept
/// - `error` that [RefusalRecovery] readied to go again (FUP-406: a handoff
///   photo whose upload expired) → kept pending without using a retry
/// - `error` → mark failed (retry up to 3 times via [SyncQueue])
///
/// A refused `create` also rejects the operations queued behind it for that
/// entity: the server never stored it, so they could only loop on a
/// transient "not found". A delivery pickup refused for good is reported
/// through [PickupRejectedHandler], so its trip's check-ins can be dropped.
///
/// Check-ins (`location_ping`) fill a batch only after every other pending
/// operation: a trip's check-ins can only be accepted once its pickup is,
/// and check-ins that wait as `deferred` never hold back other writes.
///
/// Error handling per HTTP error:
/// - Network/timeout → revert to pending without retry count increment
/// - 401 → revert (AuthInterceptor should have refreshed token)
/// - 403 `AUTH_025` (account suspended) → revert without a retry and raise
///   [SessionSignals.accountSuspended]; the queue stays for the next sign-in
/// - 429 → revert (rate limited, try again later)
/// - 410 `ACCOUNT_004` (account being or already deleted) → revert without a
///   retry, stop this sync and raise [SessionSignals.accountGone]; for a
///   finished deletion this user's operations are never sent again
/// - Other → mark failed with retry count increment
///
/// Ethiopian context:
/// - Batch processing minimizes HTTP requests (expensive mobile data)
/// - Debounced connectivity prevents rapid sync trigger/abort on 3G
/// - 30s timeouts account for slow rural connectivity
///
/// See: `specs/contracts/sync-protocol.md`
class SyncExecutor {
  final SyncQueue _syncQueue;
  final ConnectivityMonitor _connectivityMonitor;
  final Dio _dio;
  final String _clientId;
  final ConflictHandler? _onConflict;
  final ConflictResolver? _conflictResolver;
  final ConflictNotificationService? _conflictNotificationService;
  final VoidCallback? _onSyncComplete;
  final GetCurrentUserIdCallback? _getCurrentUserId;
  final SecurityEvents _securityEvents;
  final SessionSignals _sessionSignals;
  final KycRejectionHandler? _onKycRequired;
  final PermanentRejectionHandler? _onPermanentRejection;
  final LocationSharingEndedHandler? _onLocationSharingEnded;
  final PickupRejectedHandler? _onPickupRejected;
  final OperationPreflight? _preflight;
  final OperationSyncedHandler? _onOperationSynced;
  final RefusalRecovery? _recoverRefused;
  final RatingDeliveryCheck? _ratingAwaitsDelivery;

  /// FUP-570: the entities whose name refusal was already told while the app
  /// runs (`entityType:entityId`), so a reconnect's retries do not tell it
  /// again. Cleared when a profile edit saves a name.
  final Set<String> _toldNameMissing = {};

  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  StreamSubscription<void>? _stepUpSubscription;
  StreamSubscription<void>? _enqueueSubscription;
  Timer? _enqueueDebounce;
  bool _isSyncing = false;

  /// Entities (`entityType:entityId`) with an operation, other than an order
  /// command, that the server answered `APP_UPDATE_REQUIRED`
  /// (sync-protocol.md 1.17.0). That operation stays pending for the updated
  /// build, but sending it again from this build could only get the same
  /// answer, and an operation queued behind it for the same entity (an update
  /// after a held create) could only get a transient "not found" and burn its
  /// retries. So batches skip every pending operation of a held entity while
  /// this executor lives. In memory only (unlike
  /// [SecurityEvents.appUpdateRequired], kept per build since FUP-75): a
  /// restart sends them once more. Only these wait: every other entity,
  /// delivery handoffs included, keeps syncing.
  final Set<String> _heldForUpdate = {};

  /// Users whose account the server reported deleted for good
  /// (`410 ACCOUNT_004` in a state other than `in_progress`). Their batches
  /// can only get the same answer, so they are not sent again; the AuthBloc
  /// wipes the operations. A deletion still `in_progress` can abort, so it
  /// only stops the current sync.
  final Set<String?> _deletedAccounts = {};

  /// Trips whose check-ins the server answered `deferred`
  /// (`LOCATION_NOT_ACTIVE`, LT-08): their pickup is not on the road yet.
  /// Each sync sends only one of their pings, the oldest, as a probe; the
  /// rest wait until a probe is answered with anything but `deferred`, so a
  /// pickup that stays deferred for days does not resend every waiting ping
  /// on every sync. In memory: after a restart the first sync learns it
  /// again.
  final Set<String> _deferredPingTrips = {};

  /// Trips of [_deferredPingTrips] already probed in the current sync run.
  final Set<String> _probedPingTrips = {};

  /// Entities (`entityType:entityId`) whose [OperationPreflight] answered
  /// "not yet" in the current sync run (a listing whose photos could not be
  /// uploaded). Their operations wait for the next run, so one sync tries an
  /// upload once instead of on every batch.
  final Set<String> _notReadyThisRun = {};

  static String _entityKey(SyncOperation op) =>
      '${op.entityType}:${op.entityId}';

  /// Stream controller for sync batch results (for UI observation).
  final StreamController<SyncBatchResult> _resultController =
      StreamController<SyncBatchResult>.broadcast();

  /// Maximum operations per sync batch.
  /// 50 operations keeps request size reasonable on slow 3G networks.
  static const int batchSize = 50;

  /// API endpoint for sync operations.
  static const String syncEndpoint = '/sync';

  /// Brief delay between consecutive batch processing within a single
  /// syncNow() call, to avoid overwhelming the server.
  static const Duration batchDelay = Duration(seconds: 1);

  /// Debounce window for enqueue-triggered sync.
  /// Coalesces rapid enqueues (e.g., user creates multiple listings) into
  /// a single sync call, avoiding unnecessary server round-trips.
  static const Duration enqueueDebounceDuration = Duration(seconds: 3);

  /// Retry delays for exponential backoff within a single syncNow() call.
  /// After each batch-level failure, wait progressively longer before retrying.
  static const List<Duration> retryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 45),
  ];

  /// Creates a SyncExecutor.
  ///
  /// Parameters:
  /// - [syncQueue]: Isar-backed queue of pending sync operations
  /// - [connectivityMonitor]: Network connectivity monitor
  /// - [dio]: Dio HTTP client (should have AuthInterceptor attached)
  /// - [clientId]: Unique device identifier for the sync protocol
  /// - [onConflict]: Optional callback for conflict resolution (legacy, use conflictResolver)
  /// - [conflictResolver]: Service for resolving conflicts (updates local Isar with server data)
  SyncExecutor({
    required SyncQueue syncQueue,
    required ConnectivityMonitor connectivityMonitor,
    required Dio dio,
    required String clientId,
    ConflictHandler? onConflict,
    ConflictResolver? conflictResolver,
    ConflictNotificationService? conflictNotificationService,
    VoidCallback? onSyncComplete,
    GetCurrentUserIdCallback? getCurrentUserId,
    SecurityEvents? securityEvents,
    SessionSignals? sessionSignals,
    KycRejectionHandler? onKycRequired,
    PermanentRejectionHandler? onPermanentRejection,
    LocationSharingEndedHandler? onLocationSharingEnded,
    PickupRejectedHandler? onPickupRejected,
    OperationPreflight? preflight,
    OperationSyncedHandler? onOperationSynced,
    RefusalRecovery? recoverRefused,
    RatingDeliveryCheck? ratingAwaitsDelivery,
  })  : _syncQueue = syncQueue,
        _connectivityMonitor = connectivityMonitor,
        _dio = dio,
        _clientId = clientId,
        _onConflict = onConflict,
        _conflictResolver = conflictResolver,
        _conflictNotificationService = conflictNotificationService,
        _onSyncComplete = onSyncComplete,
        _getCurrentUserId = getCurrentUserId,
        _securityEvents = securityEvents ?? SecurityEvents.instance,
        _sessionSignals = sessionSignals ?? SessionSignals.instance,
        _onKycRequired = onKycRequired,
        _onPermanentRejection = onPermanentRejection,
        _onLocationSharingEnded = onLocationSharingEnded,
        _onPickupRejected = onPickupRejected,
        _preflight = preflight,
        _onOperationSynced = onOperationSynced,
        _recoverRefused = recoverRefused,
        _ratingAwaitsDelivery = ratingAwaitsDelivery;

  /// Stream of sync batch results for UI indicators.
  ///
  /// Emits a [SyncBatchResult] after each batch is processed.
  /// Useful for showing sync progress, error counts, etc.
  Stream<SyncBatchResult> get onSyncResult => _resultController.stream;

  /// Whether the executor is currently processing operations.
  bool get isSyncing => _isSyncing;

  /// Start listening to connectivity changes and auto-syncing.
  ///
  /// When connectivity is detected (debounced), triggers [syncNow].
  /// Call [stop] to stop listening.
  void start() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription =
        _connectivityMonitor.onConnectivityChanged.listen(
      (results) async {
        if (_connectivityMonitor.isConnectedFromResults(results)) {
          // Reset permanently failed operations so they get retried
          final resetCount = await _syncQueue.retryFailed();
          if (resetCount > 0) {
            debugPrint('[SYNC] reset $resetCount failed ops on reconnect');
          }
          syncNow();
        }
      },
    );

    // Operations held back by a step-up (AUTH_040) are still pending: send
    // them as soon as the user has re-authenticated.
    _stepUpSubscription?.cancel();
    _stepUpSubscription = _securityEvents.onStepUpCompleted.listen((_) {
      syncNow();
    });

    // Trigger sync when a new operation is enqueued (debounced).
    // Rapid enqueues (e.g., 5 listings in a row) coalesce into one sync call.
    _enqueueSubscription?.cancel();
    _enqueueSubscription = _syncQueue.onEnqueued.listen((_) {
      _enqueueDebounce?.cancel();
      _enqueueDebounce = Timer(enqueueDebounceDuration, () {
        syncNow();
      });
    });
  }

  /// Trigger an immediate sync attempt.
  ///
  /// Returns early with [SyncBatchStatus.skipped] if already syncing.
  /// Verifies actual internet access before processing.
  /// Processes all pending batches until the queue is empty or
  /// an unrecoverable error occurs.
  ///
  /// Returns an aggregated [SyncBatchResult] across all batches processed.
  Future<SyncBatchResult> syncNow() async {
    if (_isSyncing) {
      debugPrint('[SYNC] skipped — already syncing');
      return const SyncBatchResult.skipped();
    }

    _isSyncing = true;
    _probedPingTrips.clear();
    _notReadyThisRun.clear();
    var aggregated = const SyncBatchResult.empty();
    debugPrint('[SYNC] syncNow() started');

    try {
      // Recover any operations stuck in 'syncing' from a previous crash/kill.
      final recovered = await _syncQueue.recoverStaleSyncing();
      if (recovered > 0) {
        debugPrint('[SYNC] recovered $recovered stale syncing ops');
      }

      // Quick check: if OS reports no network, skip the expensive HTTP call
      final connected = await _connectivityMonitor.isConnected();
      debugPrint('[SYNC] OS connectivity: $connected');
      if (!connected) {
        const result = SyncBatchResult.noInternet();
        _resultController.add(result);
        return result;
      }

      // Verify actual internet access (ping /health)
      final hasInternet = await _connectivityMonitor.hasInternetAccess();
      debugPrint('[SYNC] health check: $hasInternet');
      if (!hasInternet) {
        const result = SyncBatchResult.noInternet();
        _resultController.add(result);
        return result;
      }

      var consecutiveFailures = 0;

      // Process batches until queue is empty or max retries exceeded
      while (consecutiveFailures < retryDelays.length) {
        final result = await executeBatch();
        debugPrint(
          '[SYNC] batch result: ${result.status} '
          '(${result.succeeded}/${result.total} ok, '
          '${result.failed} failed, err: ${result.errorMessage})',
        );
        if (result.operationErrors.isNotEmpty) {
          for (final entry in result.operationErrors.entries) {
            debugPrint('[SYNC] op ${entry.key} failed: ${entry.value}');
          }
        }
        aggregated = aggregated.merge(result);

        if (!_resultController.isClosed) {
          _resultController.add(result);
        }

        // Queue is empty
        if (result.status == SyncBatchStatus.empty) break;

        // The account is being or has been deleted: never retry here.
        if (result.status == SyncBatchStatus.accountDeleted) break;

        // Only deferrals remain (server can't verify yet — e.g. a QR secret hasn't
        // synced). No forward progress is possible this session, so stop WITHOUT
        // backoff, retries, or a failure result. The ops stay pending and the next
        // sync trigger (connectivity change / periodic worker) retries them.
        // Same for operations waiting on a step-up: they stay pending until
        // the user re-authenticates (the stepUpCompleted listener resyncs).
        if (result.deferred + result.stepUpRequired > 0 &&
            result.succeeded == 0 &&
            result.conflicted == 0 &&
            !result.hasErrors) {
          break;
        }

        // Batch succeeded — reset failure counter, check for more
        if (!result.hasErrors) {
          consecutiveFailures = 0;

          final remaining = await _syncQueue.getPendingCount();
          if (remaining == 0) break;

          await Future<void>.delayed(batchDelay);
          continue;
        }

        // Auth, rate limit, or network errors — stop immediately, don't retry
        // within this call. The periodic worker or connectivity listener will
        // trigger a fresh syncNow() when conditions improve.
        if (result.status == SyncBatchStatus.authError ||
            result.status == SyncBatchStatus.rateLimited ||
            result.status == SyncBatchStatus.networkError) {
          break;
        }

        // Nothing is left to send (every failure was a rejection for good or
        // ran out of retries): stop instead of backing off for nothing.
        if (await _syncQueue.getPendingCount() == 0) break;

        // Other errors — apply exponential backoff
        if (consecutiveFailures < retryDelays.length) {
          await Future<void>.delayed(retryDelays[consecutiveFailures]);
        }
        consecutiveFailures++;
      }

      // Notify listener that sync completed (for match refresh, etc.)
      if (aggregated.succeeded > 0) {
        _onSyncComplete?.call();
      }

      return aggregated;
    } on Object catch (e) {
      final result = SyncBatchResult(
        status: SyncBatchStatus.error,
        errorMessage: e.toString(),
      );
      if (!_resultController.isClosed) {
        _resultController.add(result);
      }
      return result;
    } finally {
      await _releaseDepartedStepUpHolds();
      _isSyncing = false;
    }
  }

  /// Holder key prefix of this executor's operations in
  /// [SecurityEvents.holdStepUp].
  static const stepUpHolderPrefix = 'sync:';

  static String _stepUpHolder(String operationId) =>
      '$stepUpHolderPrefix$operationId';

  /// Let go of the step-up holds whose operation no longer waits in the
  /// queue (FUP-24): rejected with the entity whose `create` was refused,
  /// out of retries, or removed. A held operation that was answered is let
  /// go in [_processResponse]; this catches the ones that left unsent.
  /// Never throws: a failed read keeps the holds for the next run.
  Future<void> _releaseDepartedStepUpHolds() async {
    final holders = _securityEvents.stepUpHolders(stepUpHolderPrefix);
    if (holders.isEmpty) return;
    try {
      final departed = <String>[];
      for (final holder in holders) {
        final op = await _syncQueue.getOperation(
          holder.substring(stepUpHolderPrefix.length),
        );
        final waits = op != null &&
            (op.status == SyncStatus.pending ||
                op.status == SyncStatus.syncing);
        if (!waits) departed.add(holder);
      }
      _securityEvents.releaseStepUpHolds(departed);
    } on Object catch (e) {
      debugPrint('[SYNC] step-up hold check failed: $e');
    }
  }

  /// Execute a single batch of sync operations.
  ///
  /// Fetches up to [batchSize] pending operations, sends them as a batch
  /// POST /sync request, and processes per-operation results.
  ///
  /// Returns [SyncBatchResult] with counts of succeeded/conflicted/failed.
  Future<SyncBatchResult> executeBatch() async {
    // A batch sent outside syncNow is a sync run of its own (probes, LT-08).
    if (!_isSyncing) {
      _probedPingTrips.clear();
      _notReadyThisRun.clear();
    }
    final currentUserId = await _getCurrentUserId?.call();
    if (_deletedAccounts.contains(currentUserId)) {
      return const SyncBatchResult(status: SyncBatchStatus.accountDeleted);
    }
    // While an entity is held, read past its operations (the queue holds at
    // most maxQueueSize) so they cannot starve newer ones. Check-ins come
    // after every other operation (LT-08): they depend on the trip's pickup,
    // and a run of deferred ones must not hold back other writes.
    final readLimit =
        _heldForUpdate.isEmpty ? batchSize : SyncQueue.maxQueueSize;
    final pending = (await _syncQueue.getPendingOperationsForUser(
      userId: currentUserId,
      limit: readLimit,
      exceptEntityType: locationPingEntityType,
    ))
        .where((op) => !_heldForUpdate.contains(_entityKey(op)))
        .take(batchSize)
        .toList();
    if (pending.length < batchSize) {
      // A trip whose pings were deferred sends one probe per sync run; read
      // past its other pings so the pings of another trip still go.
      final pings = await _syncQueue.getPendingOperationsForUser(
        userId: currentUserId,
        limit: _deferredPingTrips.isEmpty ? readLimit : SyncQueue.maxQueueSize,
        onlyEntityType: locationPingEntityType,
      );
      for (final op in pings) {
        if (pending.length >= batchSize) break;
        if (_heldForUpdate.contains(_entityKey(op))) continue;
        final tripId = tripIdOfLocationPing(op.entityId);
        if (tripId != null &&
            _deferredPingTrips.contains(tripId) &&
            !_probedPingTrips.add(tripId)) {
          continue;
        }
        pending.add(op);
      }
    }
    final held = await _holdNotReady(pending);
    if (pending.isEmpty) {
      // Only operations still being readied: they count as deferred, so the
      // run stops without backoff or a failure and tries again next time.
      return held == 0
          ? const SyncBatchResult.empty()
          : SyncBatchResult(total: held, deferred: held);
    }
    final result = await _sendBatch(pending, currentUserId);
    return held == 0 ? result : result.withHeldBack(held);
  }

  /// Runs the [OperationPreflight] over [pending] in queue order and removes
  /// the operations that cannot go yet, with every later operation of the
  /// same entity. Returns how many were held back. A preflight that throws
  /// counts as "not yet".
  Future<int> _holdNotReady(List<SyncOperation> pending) async {
    final preflight = _preflight;
    if (preflight == null || pending.isEmpty) return 0;
    var held = 0;
    final ready = <SyncOperation>[];
    for (final op in pending) {
      final key = _entityKey(op);
      var go = !_notReadyThisRun.contains(key);
      if (go) {
        try {
          go = await preflight(op);
        } on Object catch (e) {
          debugPrint('[SYNC] preflight failed for ${op.entityType}: $e');
          go = false;
        }
      }
      if (go) {
        ready.add(op);
      } else {
        // FUP-336: a drop-off check-in waits only for its arrival photo,
        // which this run's batch may attach: it is asked again in the next
        // batch instead of waiting for the next run.
        if (op.entityType != handoffCheckInEntityType) {
          _notReadyThisRun.add(key);
        }
        held++;
      }
    }
    pending
      ..clear()
      ..addAll(ready);
    return held;
  }

  /// Sends [pending] as one `POST /sync` batch and settles each result.
  Future<SyncBatchResult> _sendBatch(
    List<SyncOperation> pending,
    String? currentUserId,
  ) async {
    // Mark all as syncing to prevent concurrent processing
    for (final op in pending) {
      await _syncQueue.markAsSyncing(op.operationId);
    }

    // Build batch request per sync-protocol.md
    final syncBatchId = generateBatchId();
    final requestBody = _buildSyncRequest(syncBatchId, pending);

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        syncEndpoint,
        data: requestBody,
      );

      if (response.data == null) {
        await _markBatchFailed(pending);
        return SyncBatchResult(
          total: pending.length,
          failed: pending.length,
          status: SyncBatchStatus.error,
          errorMessage: 'Empty response from server',
        );
      }

      // NB: do NOT log the raw response — it can contain sensitive fields
      // (e.g. delivery QR nonce). Per-operation outcomes are logged (redacted)
      // by the caller from the SyncBatchResult instead.
      return await _processResponse(pending, response.data!);
    } on DioException catch (e) {
      return await _handleDioError(e, pending, currentUserId);
    } on Object catch (e) {
      await _markBatchFailed(pending);
      return SyncBatchResult(
        total: pending.length,
        failed: pending.length,
        status: SyncBatchStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  /// Build the sync batch request body per sync-protocol.md.
  Map<String, dynamic> _buildSyncRequest(
    String syncBatchId,
    List<SyncOperation> operations,
  ) {
    return {
      'syncBatchId': syncBatchId,
      'clientId': _clientId,
      'operations': operations
          .map(
            (op) => {
              'operationId': op.operationId,
              'idempotencyKey': op.idempotencyKey,
              'entityType': op.entityType,
              'entityId': op.entityId,
              'action': op.action,
              'data': wireOperationData(
                op.data,
                entityType: op.entityType,
                entityId: op.entityId,
              ),
              'timestamp': op.createdAt.toIso8601String(),
              'platform': SyncQueue.platform,
            },
          )
          .toList(),
    };
  }

  /// Process the server's batch response and update queue statuses.
  Future<SyncBatchResult> _processResponse(
    List<SyncOperation> operations,
    Map<String, dynamic> response,
  ) async {
    final results =
        (response['results'] as List?)?.cast<Map<String, dynamic>>() ?? [];

    var succeeded = 0;
    var conflicted = 0;
    var failed = 0;
    var deferred = 0;
    var stepUpRequired = 0;
    final stepUpWaiting = <StepUpRequired>[];
    final operationErrors = <String, String>{};
    final rejected = <(SyncOperation, String?)>[];
    final heldForUpdate = <(SyncOperation, String)>[];
    final stepUpHeld = <String>{};
    final conflictedDeliveries = <(SyncOperation, Map<String, dynamic>)>[];
    final behindRefusedPickup = <SyncOperation>[];
    final outOfRetriesForName = <(SyncOperation, String)>[];
    var nameSaved = false;

    // Build lookup map for O(1) access by operationId
    final opMap = {for (final op in operations) op.operationId: op};

    // Track which operations received a response
    final processed = <String>{};

    for (final result in results) {
      final operationId = result['operationId'] as String?;
      if (operationId == null) continue;

      processed.add(operationId);
      final operation = opMap[operationId];
      if (operation == null) continue;

      final status = result['status'] as String?;
      final message = result['message'] as String?;
      final serverData = result['serverData'] as Map<String, dynamic>?;
      final serverVersion = result['serverVersion'] as int?;

      if (operation.entityType == locationPingEntityType) {
        _notePingAnswer(operation, status, message);
      }

      switch (status) {
        case 'success':
          await _syncQueue.markAsSynced(operationId);
          await _notifySynced(operation);
          _noteAccepted(operation);
          nameSaved = nameSaved || _savesName(operation);
          succeeded++;

        case 'conflict':
          // Server wins — resolve conflict by updating local Isar
          if (serverData != null) {
            // Use ConflictResolver if available (preferred)
            if (_conflictResolver != null) {
              try {
                await _conflictResolver.resolve(
                  operation: operation,
                  serverData: serverData,
                  serverVersion: serverVersion ?? 0,
                );

                // Notify UI about the resolved conflict
                _conflictNotificationService?.notify(
                  ConflictEvent(
                    operation: operation,
                    serverData: serverData,
                    serverVersion: serverVersion ?? 0,
                    entityType: operation.entityType,
                    entityId: operation.entityId,
                    resolvedAt: DateTime.now().toUtc(),
                  ),
                );
              } on ConflictResolutionException {
                // If conflict resolution fails, mark as failed for retry
                await _syncQueue.markAsFailed(operationId);
                failed++;
                continue;
              }
            }
            // Fall back to legacy conflict handler if provided
            else if (_onConflict != null) {
              await _onConflict(operation, serverData, serverVersion ?? 0);
            }
            if (operation.entityType == 'delivery') {
              conflictedDeliveries.add((operation, serverData));
            }
          }
          await _syncQueue.markAsSynced(operationId);
          conflicted++;

        case 'duplicate':
          // Already processed by server — safe to remove from queue
          await _syncQueue.markAsSynced(operationId);
          await _notifySynced(operation);
          _noteAccepted(operation);
          nameSaved = nameSaved || _savesName(operation);
          succeeded++;

        case 'deferred':
          // Server can't verify this op YET (e.g. a delivery pickup/confirm whose
          // QR secret hasn't synced up from the farmer). Re-queue WITHOUT burning a
          // retry so it is retried later; the server hard-fails it if it stays
          // unverifiable past its window. Offline-first: the op is never lost.
          // Tracked as `deferred` (NOT `failed`) so it triggers no backoff/failure
          // UI; the runSync loop stops the session when only deferrals remain.
          await _syncQueue.revertToPending(operationId);
          deferred++;

        default:
          // Step-up (AUTH_040 password, AUTH_041 Fayda for higher-risk payments): the
          // op is valid, so keep it pending WITHOUT burning a retry and never
          // mark it failed; it goes again after the user re-authenticates.
          if (status == 'error' && isStepUpRequiredMessage(message)) {
            await _syncQueue.revertToPending(operationId);
            stepUpRequired++;
            final waiting = StepUpRequired(
              withFayda: isFaydaStepUpRequiredMessage(message),
              kind: _stepUpKindOf(operation),
            );
            stepUpWaiting.add(waiting);
            stepUpHeld.add(operationId);
            _securityEvents.holdStepUp(
              _stepUpHolder(operationId),
              withFayda: waiting.withFayda,
              kind: waiting.kind,
            );
            continue;
          }
          // Minimum-version gate (ESC-25, spec K1): it is meant for order
          // commands. Any other operation is valid as it is, so keep it
          // pending WITHOUT burning a retry for the updated build to send,
          // never undo it, and stop sending it (and the operations queued
          // behind it for the same entity) from this build.
          if (status == 'error' &&
              isAppUpdateRequiredMessage(message) &&
              operation.entityType != 'order') {
            await _syncQueue.revertToPending(operationId);
            _heldForUpdate.add(_entityKey(operation));
            heldForUpdate.add((operation, message!));
            deferred++;
            continue;
          }
          // KYC gate (ORDER_KYC_REQUIRED): replaying the same payload can't
          // pass until the buyer verifies, so reject it and let the caller
          // undo the optimistic local change; the buyer pays again after.
          if (status == 'error' && isKycRequiredMessage(message)) {
            operationErrors[operationId] = message!;
            await _syncQueue.markAsRejected(operationId);
            try {
              await _onKycRequired?.call(operation, message);
            } on Object catch (e) {
              debugPrint('[SYNC] KYC rejection handler failed: $e');
            }
            _securityEvents.emit(_kycEvent(operation, message));
            failed++;
            continue;
          }
          // FUP-406: an error the caller can mend once (a handoff photo
          // whose upload expired is uploaded again) keeps the operation
          // pending without using a retry.
          if (status == 'error' &&
              message != null &&
              await _readiedAgain(operation, message)) {
            await _syncQueue.revertToPending(operationId);
            deferred++;
            continue;
          }
          // 'error' or unknown status — capture per-operation error message
          // for fraud detection codes (FRAUD_DUPLICATE_LISTING,
          // FRAUD_VELOCITY_EXCEEDED) and other server rejections.
          if (message != null) {
            operationErrors[operationId] = message;
          }
          // FUP-493: a status change sent on top of a pickup the server
          // refused for good, answered while the server still holds the
          // delivery `pending`, goes with that pickup, whenever it was
          // tapped (also while the pickup's own sync ran) and even if the
          // app died before the pickup's refusal was settled.
          if (status == 'error' &&
              await _isBehindRefusedPickup(operation, message, {
                for (final (refused, _) in rejected) refused.operationId,
              })) {
            await _syncQueue.markAsRejected(operationId);
            behindRefusedPickup.add(operation);
            failed++;
            continue;
          }
          // WC-281: a delivery, handoff or check-in a Lite build inherited
          // from a full-app install. The Lite server never takes it and the
          // user has nothing to act on: removed, not counted as a failure
          // (no "partial" batch, no backoff, no error kept for it) and not
          // announced.
          if (isLiteDeliveryNotAvailableMessage(message)) {
            await _syncQueue.dropOperation(operationId);
            operationErrors.remove(operationId);
            continue;
          }
          // Permanent server rejections (fraud, validation, ORDER_*) will
          // never succeed on retry, so mark them rejected (retryFailed()
          // skips them); they are settled after the batch.
          if (_isPermanentRejection(message) ||
              _isForbiddenListingMessage(operation, message) ||
              _isRefusedProfileEdit(operation, message) ||
              await _isRatingRefusedForGood(operation, message)) {
            await _syncQueue.markAsRejected(operationId);
            rejected.add((operation, message));
          } else {
            await _syncQueue.markAsFailed(operationId);
            // FUP-570: a create refused for a profile without a name is
            // retried like any other code, and explained when its last
            // retry is spent (markAsFailed counts from the read the batch
            // was built from).
            if (message != null &&
                _needsName(message) &&
                operation.retryCount + 1 >= SyncQueue.maxRetries) {
              outOfRetriesForName.add((operation, message));
            }
          }
          failed++;
      }
    }

    // Operations not in the response may not have been received by the server
    // (partial response). Revert to pending without burning retry count so
    // they are retried in the next batch.
    for (final op in operations) {
      if (!processed.contains(op.operationId)) {
        await _syncQueue.revertToPending(op.operationId);
        failed++;
      }
    }

    await _settleRejections(rejected);
    await _settleBehindRefusedPickup(behindRefusedPickup);
    await _settleConflictedHandoffs(conflictedDeliveries);
    _announceOncePerEntity(heldForUpdate);
    if (nameSaved) {
      // FUP-570: the creates refused for a profile without a name can pass
      // now. Their spent retries are given back, as a reconnect does, so
      // they go in this sync run; a refusal in the same batch, answered
      // before the name was saved, is not announced.
      _toldNameMissing.clear();
      await _syncQueue.retryFailed();
    } else {
      // Told once per entity while the app runs, not after every
      // reconnect's retries.
      _announceOncePerEntity([
        for (final held in outOfRetriesForName)
          if (_toldNameMissing.add('${held.$1.entityType}:${held.$1.entityId}'))
            held,
      ]);
    }

    // An operation held for a step-up that got any other answer now (sent,
    // refused, failed) no longer waits for it (FUP-24). One the response
    // left out is still unanswered and keeps its hold.
    _securityEvents.releaseStepUpHolds([
      for (final id in processed)
        if (!stepUpHeld.contains(id)) _stepUpHolder(id),
    ]);
    // Operations rejected along with a refused create left without an answer.
    await _releaseDepartedStepUpHolds();

    if (stepUpRequired > 0) {
      // One prompt for the batch. Fayda wins: after a Fayda login the
      // password-tier ops still need a password, and the retry asks again.
      // It names what its ops are (FUP-181).
      _securityEvents.emit(StepUpRequired.forAll(stepUpWaiting));
    }

    // Use the first fraud-related error as the batch error message for UI
    final fraudError = operationErrors.values.cast<String?>().firstWhere(
          (msg) =>
              msg != null &&
              (msg.contains('FRAUD_DUPLICATE_LISTING') ||
                  msg.contains('FRAUD_VELOCITY_EXCEEDED') ||
                  isFraudAccountHeldMessage(msg)),
          orElse: () => null,
        );

    return SyncBatchResult(
      total: operations.length,
      succeeded: succeeded,
      conflicted: conflicted,
      failed: failed,
      deferred: deferred,
      stepUpRequired: stepUpRequired,
      status: failed > 0 ? SyncBatchStatus.partial : SyncBatchStatus.success,
      errorMessage: fraudError,
      operationErrors: operationErrors,
    );
  }

  /// Track which trips' check-ins wait as `deferred` (see
  /// [_deferredPingTrips]). A deferral puts the trip in probe mode (and
  /// counts as this run's probe). A stored ping or a `LOCATION_*` refusal
  /// ends it: the server decided, so the trip's other pings go from the next
  /// batch on. A transient error tells nothing and keeps it.
  void _notePingAnswer(
    SyncOperation operation,
    String? status,
    String? message,
  ) {
    final tripId = tripIdOfLocationPing(operation.entityId);
    if (tripId == null) return;
    if (status == 'deferred') {
      _deferredPingTrips.add(tripId);
      _probedPingTrips.add(tripId);
    } else if (status == 'success' ||
        status == 'duplicate' ||
        (status == 'error' && isLocationRejectionMessage(message))) {
      if (_deferredPingTrips.remove(tripId)) _probedPingTrips.remove(tripId);
    }
  }

  /// Handle Dio-level errors (network, auth, rate limit, server errors).
  Future<SyncBatchResult> _handleDioError(
    DioException error,
    List<SyncOperation> operations,
    String? currentUserId,
  ) async {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        // Network errors are transient — the operation payload is valid,
        // only the transport failed. Revert without burning retry count.
        await _revertBatchToPending(operations);
        return SyncBatchResult(
          total: operations.length,
          failed: operations.length,
          status: SyncBatchStatus.networkError,
          errorMessage: error.message,
        );

      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode;

        // 410 ACCOUNT_004 (sync-protocol.md 1.26.0): nothing was applied and
        // the same batch can only get the same answer. Keep the operations
        // without burning a retry (a wipe or the user's own deletion settles
        // them) and let the AuthBloc decide whether to wipe.
        final goneState = accountGoneState(statusCode, error.response?.data);
        if (goneState != null) {
          await _revertBatchToPending(operations);
          if (goneState != deletionInProgressState) {
            _deletedAccounts.add(currentUserId);
          }
          _sessionSignals.accountGone(goneState);
          return SyncBatchResult(
            total: operations.length,
            status: SyncBatchStatus.accountDeleted,
            errorMessage: accountGoneCode,
          );
        }

        if (statusCode == 401 || statusCode == 403) {
          // AuthInterceptor should have handled refresh.
          // If we still got 401, the refresh failed.
          // Revert to pending (don't burn retry count — auth is transient).
          await _revertBatchToPending(operations);
          // 403 AUTH_025 (sync-protocol.md 1.48.0): the account is suspended
          // and nothing was applied. End the session now, as a rejected
          // refresh does; the queue stays for the next sign-in.
          if (isAccountSuspended(statusCode, error.response?.data)) {
            _sessionSignals.accountSuspended();
          }
          return SyncBatchResult(
            total: operations.length,
            failed: operations.length,
            status: SyncBatchStatus.authError,
            errorMessage: 'Authentication failed',
          );
        }

        if (statusCode == 429) {
          // Rate limited — revert without burning retry count.
          await _revertBatchToPending(operations);
          return SyncBatchResult(
            total: operations.length,
            failed: operations.length,
            status: SyncBatchStatus.rateLimited,
            errorMessage: 'Rate limited',
          );
        }

        // 400/422 are permanent client rejections (malformed/invalid request):
        // retrying can never succeed, so mark them rejected (fail immediately)
        // instead of burning 3 retries with exponential backoff. Other 4xx/5xx
        // stay retryable.
        if (statusCode == 400 || statusCode == 422) {
          for (final op in operations) {
            await _syncQueue.markAsRejected(op.operationId);
          }
          await _settleRejections([for (final op in operations) (op, null)]);
        } else {
          await _markBatchFailed(operations);
        }
        return SyncBatchResult(
          total: operations.length,
          failed: operations.length,
          status: SyncBatchStatus.error,
          errorMessage: error.message,
        );

      default:
        await _markBatchFailed(operations);
        return SyncBatchResult(
          total: operations.length,
          failed: operations.length,
          status: SyncBatchStatus.error,
          errorMessage: error.message,
        );
    }
  }

  /// The KYC prompt event, with the rejected payment so the UI can send it
  /// again once the buyer is verified.
  static KycRequired _kycEvent(SyncOperation operation, String message) {
    String? method;
    String? reference;
    try {
      final data = jsonDecode(operation.data);
      if (data is Map) {
        method = data['paymentMethod']?.toString();
        reference = data['cbeTransactionId']?.toString();
      }
    } on FormatException {
      // No payload to resubmit; the buyer pays again by hand.
    }
    return KycRequired(
      orderId: operation.entityId,
      message: message,
      paymentMethod: method,
      paymentReference: reference,
    );
  }

  /// Whether a server error message indicates a permanent rejection.
  ///
  /// Permanent rejections (fraud detection, validation) will never succeed
  /// on retry, so these operations should not be retried on reconnect.
  /// DELIVERY_ORDER_REQUIRED is deterministic: the queued payload lacks an
  /// orderId and replaying the identical payload can never succeed (delivery
  /// creates enqueued before the orderId requirement shipped). Every
  /// `ORDER_*` code but `ORDER_KYC_REQUIRED` (matched earlier) is
  /// deterministic too (sync-protocol.md 1.10.0), and so are a delivery cancel
  /// refused after pickup (1.11.0), a delivery dispute that was refused or
  /// came after the 48-hour window (1.12.0, ESC-07), a message into a
  /// thread whose contact is not open (1.15.0, ESC-48), the ESC-12 part B
  /// codes (1.17.0): a restricted account or owner, a trip with bookings, a
  /// full trip, a listing with active orders, and an order command from an
  /// app below the minimum version (any other operation refused for the app
  /// version was held back earlier), and a crop listing or trip whose text
  /// holds a phone number (1.23.0, FUP-49), every `LOCATION_*` refusal
  /// of a check-in (1.31.0, LT-08), every `DELIVERY_PHOTO_*` refusal of a
  /// handoff photo (1.39.0, FRD-12), a handoff without the farmer's QR nonce
  /// (`DELIVERY_NONCE_MISSING`, FUP-138), a change to a delivery already
  /// cancelled or a trip already over (`DELIVERY_ALREADY_CANCELLED`,
  /// `TRIP_TERMINAL_STATE`, `TRIP_ALREADY_CANCELLED`, 1.45.0, FUP-128), a
  /// pickup or delivery confirm refused for its GPS (`DELIVERY_GPS_PROXIMITY`,
  /// 1.62.0, FUP-439; reverted like a refused typed code), and
  /// the FRD-08 refusals no retry
  /// can pass: every `*_UNAUTHORIZED` code but a role gate, a rating of
  /// another user's order and a changed immutable field (1.27.0, FUP-110).
  /// A role gate also answers a token without the role claim, so it retries
  /// ([isUnretryableFraudSignalMessage]). Since 1.72.0 (FUP-74) every
  /// `CROP_VALIDATION` and `TRIP_VALIDATION` is permanent too, and since
  /// 1.73.0 (FUP-553) every `DELIVERY_VALIDATION`, but the profile texts an
  /// older server still sends under them ([isListingValidationMessage],
  /// [isDeliveryValidationMessage]). The order create's profile refusals are
  /// not `ORDER_*` refusals here ([isRevertableRejectionMessage]): retried.
  static bool _isPermanentRejection(String? message) {
    if (message == null) return false;
    return message.startsWith('FRAUD_') ||
        message.startsWith('SYNC_VALIDATION') ||
        message.startsWith('DELIVERY_ORDER_REQUIRED') ||
        isRevertableRejectionMessage(message) ||
        isRevertableDeliveryRejectionMessage(message) ||
        isMessageRefusedMessage(message) ||
        isReputationRestrictedMessage(message) ||
        isTripHasBookingsMessage(message) ||
        isTripOverMessage(message) ||
        isTripCapacityExceededMessage(message) ||
        isCropHasActiveOrdersMessage(message) ||
        isAppUpdateRequiredMessage(message) ||
        isContactInTextMessage(message) ||
        isLocationRejectionMessage(message) ||
        isDeliveryPhotoRejectionMessage(message) ||
        isCheckInRefusalMessage(message) ||
        isUnretryableFraudSignalMessage(message) ||
        isListingValidationMessage(message) ||
        isDeliveryValidationMessage(message);
  }

  /// FUP-315 (sync-protocol.md 1.72.0): a profile edit refused for its values
  /// ([isProfileEditRefusalMessage]) gets the same answer every time; the
  /// phone's copy of the profile goes back to the server's. Only on a `user`
  /// operation: elsewhere these codes mean nothing to the queue.
  static bool _isRefusedProfileEdit(SyncOperation operation, String? message) =>
      operation.entityType == 'user' && isProfileEditRefusalMessage(message);

  /// FUP-546 (sync-protocol.md 1.78.0): a rating refused for its order
  /// (`RATING_FORBIDDEN`: not the buyer's, not delivered yet, or in dispute)
  /// is never resent; the handler removes the phone's copy, so the order
  /// shows no rating that the server does not hold. The not-delivered text
  /// may still be retried ([_isRatingRefusedForGood]).
  static bool _isRefusedRating(SyncOperation operation, String? message) =>
      operation.entityType == 'rating' && isRatingRefusalMessage(message);

  /// FUP-546 review: a refused rating is final, except the not-delivered
  /// text while the phone holds that the order is or is about to be
  /// delivered ([RatingDeliveryCheck]). The server can answer that text to a
  /// rating that will pass: behind a delivery confirm it held back in the
  /// same batch (`deferred`), or from its eventually consistent order read
  /// right after the confirm. A check that throws keeps the rating too: it
  /// is retried as before 1.78.0.
  Future<bool> _isRatingRefusedForGood(
    SyncOperation operation,
    String? message,
  ) async {
    if (!_isRefusedRating(operation, message)) return false;
    final check = _ratingAwaitsDelivery;
    if (check == null || !isRatingNotDeliveredMessage(message)) return true;
    try {
      return !await check(operation);
    } on Object catch (e) {
      debugPrint('[SYNC] rating delivery check failed: $e');
      return false;
    }
  }

  /// FUP-570: a create refused because a profile has no name, the user's own
  /// or a delivery party's. Retried; told once its retries are spent.
  static bool _needsName(String message) =>
      isOwnProfileIncompleteMessage(message) ||
      isDeliveryProfileIncompleteMessage(message);

  /// FUP-570: whether [operation] is a profile edit that saves a display
  /// name. Once the server applied it, a create refused for a profile
  /// without a name can pass.
  static bool _savesName(SyncOperation operation) {
    if (operation.entityType != 'user') return false;
    try {
      final data = jsonDecode(operation.data);
      final name = data is Map ? data['displayName'] : null;
      return name is String && name.trim().isNotEmpty;
    } on FormatException {
      return false;
    }
  }

  /// Asks [RefusalRecovery] whether it readied a refused [operation] to go
  /// once more. A handler that throws answers no: the refusal is settled as
  /// usual.
  Future<bool> _readiedAgain(SyncOperation operation, String message) async {
    final recover = _recoverRefused;
    if (recover == null) return false;
    try {
      return await recover(operation, message);
    } on Object catch (e) {
      debugPrint('[SYNC] refusal recovery failed: $e');
      return false;
    }
  }

  /// Whether a crop listing or trip refusal undoes the local change
  /// (sync-protocol.md 1.17.0). Only the codes that say what the server
  /// holds: a `CROP_*` or `TRIP_*` prefix alone is not deterministic.
  static bool _isRevertableListingOrTripRejection(
    String entityType,
    String? message,
  ) =>
      switch (entityType) {
        'crop_listing' => isRevertableListingRejectionMessage(message),
        'trip' => isRevertableTripRejectionMessage(message),
        _ => false,
      };

  /// Whether the client undoes the local change of a refused [operation]
  /// through [PermanentRejectionHandler]: any order refusal, any `ORDER_*`
  /// code, a refused delivery cancel, dispute or handoff, a message into a
  /// closed thread, a crop listing or trip refused by a code that says
  /// what the server holds, any refused arrival check-in (FUP-285: its
  /// mark is the operation itself, gone once rejected; the handler reads
  /// the order again, which shows a late one kept for review), a profile
  /// edit refused for its values (FUP-315: the handler puts the server's
  /// profile back), and a refused rating (FUP-546: the handler removes it).
  /// WC-281: a Lite message on a crop or trip thread refused with
  /// `MESSAGE_FORBIDDEN` ([isLiteListingMessageForbidden]).
  static bool _isForbiddenListingMessage(
    SyncOperation operation,
    String? message,
  ) =>
      operation.entityType == 'message' &&
      isLiteListingMessageForbidden(
        message,
        messageContextTypeOf(operation.data),
      );

  /// WC-281 (lite-mode.md section 7): a held account's first message on a
  /// crop or trip thread is refused with `FRAUD_ACCOUNT_HELD` and nothing is
  /// stored. Like the other message refusals the local copy is removed and
  /// the user is told why.
  static bool _isHeldAccountMessage(SyncOperation operation, String? message) =>
      operation.entityType == 'message' && isFraudAccountHeldMessage(message);

  static bool _revertsLocalChange(SyncOperation operation, String? message) =>
      operation.entityType == 'order' ||
      _isForbiddenListingMessage(operation, message) ||
      _isHeldAccountMessage(operation, message) ||
      // WC-281: a refused report has no local row. The handler has nothing
      // to undo, it only lets the operation leave the "Sync failed" count.
      operation.entityType == listingReportEntityType ||
      operation.entityType == handoffCheckInEntityType ||
      // WC-281: a refused block or unblock leaves the device's list as it
      // was before.
      operation.entityType == userBlockEntityType ||
      isRevertableRejectionMessage(message) ||
      isRevertableDeliveryRejectionMessage(message) ||
      isMessageRefusedMessage(message) ||
      _isRevertableListingOrTripRejection(operation.entityType, message) ||
      _isRefusedProfileEdit(operation, message) ||
      _isRefusedRating(operation, message);

  /// Whether a reverted [operation] leaves the "Sync failed" count
  /// ([SyncQueue.markRevertedFor]) once [PermanentRejectionHandler] returned:
  /// its local row went back to the server's view or was removed, and the
  /// user was told why, so nothing is left to act on. A crop listing or trip
  /// for the codes its revert undoes, every delivery the handler gets (it is
  /// always put back, FUP-25), a message refused because its thread is
  /// closed or, in Lite, because the listing is not open to the sender or
  /// the sender's account is held (removed, WC-281), a refused arrival
  /// check-in (nothing local to put back, FUP-285), a refused block, a
  /// refused report (WC-281), a refused profile edit (FUP-315) and a
  /// refused rating (removed, FUP-546). Orders never count.
  static bool _leavesFailedCount(SyncOperation operation, String? message) =>
      switch (operation.entityType) {
        'delivery' => true,
        handoffCheckInEntityType => true,
        userBlockEntityType => true,
        // WC-281: a refused report (no contact with the reported user, the
        // daily limit) was announced and can never be sent again.
        listingReportEntityType => true,
        'message' => isMessageRefusedMessage(message) ||
            _isForbiddenListingMessage(operation, message) ||
            _isHeldAccountMessage(operation, message),
        'user' => isProfileEditRefusalMessage(message),
        'rating' => isRatingRefusalMessage(message),
        _ => _isRevertableListingOrTripRejection(operation.entityType, message),
      };

  /// Background operations the user never made (matching analytics,
  /// check-ins): a refusal is not announced. A refused check-in has no local
  /// row to put back and only leaves a gap in the trail (sync-protocol.md
  /// Location pings). A refused handoff photo (FRD-12) is optional evidence
  /// the handoff did not need: nothing to retry, and only the arrival photo
  /// has a kept file path to forget ([_isArrivalPhoto]).
  static const _unannouncedEntityTypes = {
    'match_event',
    locationPingEntityType,
    deliveryPhotoEntityType,
  };

  /// The trucker's `{deliveryId}#arrival` photo (ESC-36): refused for good,
  /// it still goes through [PermanentRejectionHandler] (unannounced), which
  /// forgets the file path the phone kept on the delivery (FUP-373).
  static bool _isArrivalPhoto(SyncOperation operation) =>
      operation.entityType == deliveryPhotoEntityType &&
      parseDeliveryPhotoEntityId(operation.entityId)?.type == arrivalPhotoType;

  /// The UI event for a refused (or, for `APP_UPDATE_REQUIRED`, held, and
  /// for a profile without a name, out of retries) operation, for its user
  /// ([_userOf]).
  static SyncOperationRejected _rejectionEvent(
    SyncOperation operation,
    String message,
  ) =>
      SyncOperationRejected(
        entityType: operation.entityType,
        entityId: operation.entityId,
        action: operation.action,
        message: message,
        userId: _userOf(operation),
      );

  /// Tell the user, once per entity, why operations that are still queued
  /// do not go: held for an app update (this also raises
  /// [SecurityEvents.appUpdateRequired]), or out of retries because a
  /// profile has no name (FUP-570).
  void _announceOncePerEntity(List<(SyncOperation, String)> held) {
    final announced = <String>{};
    for (final (operation, message) in held) {
      if (_unannouncedEntityTypes.contains(operation.entityType)) continue;
      if (!announced.add('${operation.entityType}:${operation.entityId}')) {
        continue;
      }
      _securityEvents.emit(_rejectionEvent(operation, message));
    }
  }

  /// FUP-75: the server's minimum-version gate runs first on every order
  /// operation, so an accepted one proves this build passes it: the "update
  /// the app" flag goes ([SecurityEvents.clearAppUpdateRequired]).
  void _noteAccepted(SyncOperation operation) {
    if (operation.entityType == 'order') {
      _securityEvents.clearAppUpdateRequired();
    }
  }

  /// Settle the operations a batch just rejected for good ([message] is null
  /// when the whole batch was refused):
  /// - a refused `create` rejects the operations queued behind it for that
  ///   entity, which could only loop on a transient "not found";
  /// - a refused handoff rejects its photo waiting behind it (FRD-12), and a
  ///   pickup refused by a code that undoes it the trucker's drop-off code
  ///   registration (FUP-439) and the same user's status changes queued
  ///   after it (FUP-456);
  /// - a refused order change (or any `ORDER_*` refusal), a delivery cancel
  ///   refused after pickup, a refused delivery dispute or handoff, a message
  ///   refused because its thread's contact is not open, a crop listing or
  ///   trip change refused by a code that says what the server holds, and a
  ///   refused rating are undone through [PermanentRejectionHandler], once
  ///   per entity, with the entity's first operation in the batch whose code
  ///   undoes the change;
  /// - a reverted crop listing, trip, delivery, message or rating leaves the
  ///   "Sync failed" count ([SyncQueue.markRevertedFor]) once the handler
  ///   returned ([_leavesFailedCount]);
  /// - a refused arrival photo goes to [PermanentRejectionHandler] too, once
  ///   per entity and never announced, so its kept file path is forgotten
  ///   (FUP-373);
  /// - every refusal is announced as a [SyncOperationRejected] event, once
  ///   per entity. The batch's events go out together after every undo has
  ///   finished: a screen that reloads reads the reverted rows, and the UI
  ///   can show a refused batch as one message even when each undo waited
  ///   on a slow read.
  Future<void> _settleRejections(
    List<(SyncOperation, String?)> rejected,
  ) async {
    for (final (operation, message) in rejected) {
      if (operation.action == 'create') {
        await _syncQueue.rejectOpenOperationsFor(
          operation.entityType,
          operation.entityId,
        );
      }
      // FRD-12: a handoff photo goes with its handoff. A refused delivery
      // create, pickup or delivery confirm rejects the photo waiting behind
      // it, which could otherwise only wait for a delivery or a handoff the
      // server never took.
      if (operation.entityType == 'delivery') {
        for (final type in handoffPhotoTypesOf(
          operation.action,
          _statusOf(operation),
        )) {
          await _syncQueue.rejectOpenOperationsFor(
            deliveryPhotoEntityType,
            deliveryPhotoEntityId(operation.entityId, type),
          );
        }
        // FUP-439: a pickup refused by a code that undoes it also rejects the
        // trucker's drop-off code registration queued behind it (ESC-35).
        // The server holds that back while the delivery is pending, so it
        // could only wait, and while it waited the revert below left the
        // phone's pickup in place (another upload for the delivery was on
        // its way). The revert then flags it with the pickup, so it leaves
        // the "Sync failed" count; a refusal that undoes nothing leaves it.
        // FUP-456: the same for the trucker's own status changes queued
        // behind the pickup ("Mark in transit"), which the server answers
        // with a retried `DELIVERY_INVALID_TRANSITION` while it holds the
        // delivery `pending`.
        if (_isPickup(operation) && _revertsLocalChange(operation, message)) {
          for (final waiting in await _syncQueue.waitingOperationsFor(
            'delivery',
            operation.entityId,
          )) {
            if (_registersDropoffCode(waiting) ||
                _changesStatusAfter(waiting, operation)) {
              await _syncQueue.markAsRejected(waiting.operationId);
            }
          }
        }
      }
    }

    final settled = <String>{};
    final announcements = <SyncOperationRejected>[];
    for (final (operation, message) in rejected) {
      if (_unannouncedEntityTypes.contains(operation.entityType)) {
        // FUP-373: a refused arrival photo is not announced either, but the
        // handler forgets the file the phone kept on the delivery, so the
        // next "Arrived at drop-off" takes a new photo.
        if (_isArrivalPhoto(operation) &&
            settled.add('${operation.entityType}:${operation.entityId}')) {
          try {
            await _onPermanentRejection?.call(operation, message ?? '');
          } on Object catch (e) {
            debugPrint('[SYNC] permanent rejection handler failed: $e');
          }
        }
        continue;
      }
      if (!settled.add('${operation.entityType}:${operation.entityId}')) {
        continue;
      }
      // A later operation of the entity may carry the code that undoes the
      // change (a refused delete behind an unrelated refusal); the first one
      // is still what the user is told.
      final revert = rejected
          .where(
            (r) =>
                r.$1.entityType == operation.entityType &&
                r.$1.entityId == operation.entityId,
          )
          .where((r) => _revertsLocalChange(r.$1, r.$2))
          .firstOrNull;
      if (revert != null) {
        final (revertOp, revertMessage) = revert;
        try {
          final handler = _onPermanentRejection;
          if (handler != null) {
            await handler(revertOp, revertMessage ?? '');
            if (_leavesFailedCount(revertOp, revertMessage)) {
              await _syncQueue.markRevertedFor(
                revertOp.entityType,
                revertOp.entityId,
              );
            }
          }
        } on Object catch (e) {
          debugPrint('[SYNC] permanent rejection handler failed: $e');
        }
      }
      announcements.add(_rejectionEvent(operation, message ?? ''));
    }
    announcements.forEach(_securityEvents.emit);

    await _settleLiveTrip(rejected);
  }

  /// FUP-140: a `delivery` update answered `conflict` was not taken (server
  /// wins). The handoff photo queued behind a pickup or delivery confirm
  /// that the server's row does not show is rejected, silently, as behind a
  /// refused handoff ([handoffPhotoTypesUndoneByConflict]): the server holds
  /// a photo back until its handoff is on the row, so it could only wait.
  /// Run after the batch, so a photo of the same batch that the server
  /// answered `deferred` (and that went back to pending) goes too.
  Future<void> _settleConflictedHandoffs(
    List<(SyncOperation, Map<String, dynamic>)> conflicted,
  ) async {
    for (final (operation, serverData) in conflicted) {
      for (final type in handoffPhotoTypesUndoneByConflict(
        operation.action,
        _statusOf(operation),
        serverData,
      )) {
        await _syncQueue.rejectOpenOperationsFor(
          deliveryPhotoEntityType,
          deliveryPhotoEntityId(operation.entityId, type),
        );
      }
    }
  }

  /// Tell the check-in engine (LT-08) what a batch's refusals mean for it:
  /// sharing ended for a trip (`LOCATION_SHARING_ENDED`, once per trip), or a
  /// delivery's pickup was refused for good (its trip's check-ins would wait
  /// as `deferred` for 7 days).
  Future<void> _settleLiveTrip(List<(SyncOperation, String?)> rejected) async {
    final ended = <String>{};
    final pickups = <String>{};
    for (final (operation, message) in rejected) {
      if (operation.entityType == locationPingEntityType &&
          isLocationSharingEndedMessage(message)) {
        final tripId = tripIdOfLocationPing(operation.entityId);
        if (tripId != null) ended.add(tripId);
      } else if (operation.entityType == 'delivery' && _isPickup(operation)) {
        pickups.add(operation.entityId);
      }
    }
    for (final tripId in ended) {
      try {
        await _onLocationSharingEnded?.call(tripId);
      } on Object catch (e) {
        debugPrint('[SYNC] sharing-ended handler failed: $e');
      }
    }
    for (final deliveryId in pickups) {
      try {
        await _onPickupRejected?.call(deliveryId);
      } on Object catch (e) {
        debugPrint('[SYNC] pickup-rejected handler failed: $e');
      }
    }
  }

  /// Tell [OperationSyncedHandler] an operation was applied. A failing
  /// handler never fails the batch.
  Future<void> _notifySynced(SyncOperation operation) async {
    try {
      await _onOperationSynced?.call(operation);
    } on Object catch (e) {
      debugPrint('[SYNC] synced handler failed: $e');
    }
  }

  /// The `status` an operation's payload sets, if any.
  static Object? _statusOf(SyncOperation operation) {
    try {
      final data = jsonDecode(operation.data);
      return data is Map ? data['status'] : null;
    } on FormatException {
      return null;
    }
  }

  /// What an operation held for a step-up is, for the prompt's words
  /// (FUP-181). The server asks for one before an order's payment, a
  /// delivery dispute, and a farmer or trucker dropping out of an order they
  /// accepted (other).
  static StepUpKind _stepUpKindOf(SyncOperation operation) {
    final status = _statusOf(operation);
    if (operation.entityType == 'order' && status == 'payment_submitted') {
      return StepUpKind.payment;
    }
    if (status == 'disputed') return StepUpKind.dispute;
    return StepUpKind.other;
  }

  /// Whether a delivery operation moves the delivery to `pickedUp`.
  static bool _isPickup(SyncOperation operation) {
    try {
      final data = jsonDecode(operation.data);
      return data is Map && data['status'] == 'pickedUp';
    } on FormatException {
      return false;
    }
  }

  /// Whether a delivery operation registers the trucker's drop-off code
  /// (ESC-35: an update carrying `dropoffQrNonce`).
  static bool _registersDropoffCode(SyncOperation operation) {
    try {
      final data = jsonDecode(operation.data);
      return data is Map && data['dropoffQrNonce'] is String;
    } on FormatException {
      return false;
    }
  }

  /// FUP-456: whether a waiting delivery operation changes the status on top
  /// of a refused [pickup]: a `status` in its payload, queued after the
  /// pickup by the same user. On the trucker's phone that is "Mark in
  /// transit" (a cancel needs a pending delivery, a dispute a delivered
  /// one). It was sent at the pickup's version plus one, so while the server
  /// holds the delivery `pending` it can only be refused. Another user's
  /// status change (a buyer's confirm on a shared phone) and one queued
  /// before the pickup (the delivery's create) are never matched.
  static bool _changesStatusAfter(
    SyncOperation waiting,
    SyncOperation pickup,
  ) {
    final user = _userOf(pickup);
    return user != null &&
        _userOf(waiting) == user &&
        waiting.createdAt.isAfter(pickup.createdAt) &&
        _statusOf(waiting) is String;
  }

  /// FUP-493: whether a refused delivery [operation] is a status change sent
  /// on top of a pickup the server refused for good: the server answered
  /// `DELIVERY_INVALID_TRANSITION` from `pending` (it holds the delivery
  /// where the refused pickup left it), and the queue still holds that
  /// pickup, rejected, of the same user and queued before it
  /// ([_changesStatusAfter]). Matched when the answer arrives, not when the
  /// pickup was refused, so a "Mark in transit" tapped while the pickup's
  /// sync ran, or left waiting by an app killed before the pickup's refusal
  /// was settled, is matched too. A pickup refused in this same batch
  /// ([refusedNow]) is left to [_settleRejections], which knows its code and
  /// keeps FUP-456's rule (only a code that undoes the pickup takes the
  /// operations behind it).
  Future<bool> _isBehindRefusedPickup(
    SyncOperation operation,
    String? message,
    Set<String> refusedNow,
  ) async {
    if (operation.entityType != 'delivery' ||
        _statusOf(operation) is! String ||
        message == null ||
        !message.startsWith(deliveryTransitionFromPendingText)) {
      return false;
    }
    final queued =
        await _syncQueue.operationsFor('delivery', operation.entityId);
    return queued.any(
      (pickup) =>
          _isPickup(pickup) &&
          SyncQueue.isRejected(pickup) &&
          !refusedNow.contains(pickup.operationId) &&
          _changesStatusAfter(operation, pickup),
    );
  }

  /// FUP-493: settle the status changes a batch rejected as sent on top of a
  /// refused pickup ([_isBehindRefusedPickup]), once per delivery: the
  /// drop-off code registration and the other status changes still waiting
  /// behind that pickup are rejected with them (FUP-439, FUP-456), the
  /// delivery is put back to the server's view through
  /// [PermanentRejectionHandler], and its rejected operations leave the
  /// "Sync failed" count. Nothing is announced: the pickup's refusal is what
  /// the user is told.
  Future<void> _settleBehindRefusedPickup(List<SyncOperation> marks) async {
    final settled = <String>{};
    for (final mark in marks) {
      if (!settled.add(mark.entityId)) continue;
      final queued = await _syncQueue.operationsFor('delivery', mark.entityId);
      final pickups = [
        for (final op in queued)
          if (_isPickup(op) &&
              SyncQueue.isRejected(op) &&
              _changesStatusAfter(mark, op))
            op,
      ];
      for (final waiting in await _syncQueue.waitingOperationsFor(
        'delivery',
        mark.entityId,
      )) {
        if (pickups.any(
          (pickup) =>
              _registersDropoffCode(waiting) ||
              _changesStatusAfter(waiting, pickup),
        )) {
          await _syncQueue.markAsRejected(waiting.operationId);
        }
      }
      try {
        final handler = _onPermanentRejection;
        if (handler != null) {
          await handler(mark, deliveryTransitionFromPendingText);
          await _syncQueue.markRevertedFor('delivery', mark.entityId);
        }
      } on Object catch (e) {
        debugPrint('[SYNC] permanent rejection handler failed: $e');
      }
    }
  }

  /// The user an operation belongs to: its idempotency key starts with the
  /// user's id, the prefix the queue keeps users apart by
  /// ([SyncQueue.getPendingOperationsForUser]).
  static String? _userOf(SyncOperation operation) {
    final key = operation.idempotencyKey;
    final separator = key.indexOf(':');
    return separator > 0 ? key.substring(0, separator) : null;
  }

  /// Mark all operations in a batch as failed (increments retry count).
  Future<void> _markBatchFailed(List<SyncOperation> operations) async {
    for (final op in operations) {
      await _syncQueue.markAsFailed(op.operationId);
    }
  }

  /// Revert all operations in a batch to pending without incrementing retry count.
  /// Used for transient errors (auth, rate limit, network) where the operations
  /// are valid but the transport or auth state failed.
  Future<void> _revertBatchToPending(List<SyncOperation> operations) async {
    for (final op in operations) {
      await _syncQueue.revertToPending(op.operationId);
    }
  }

  /// Generate a UUID v4 batch ID without external dependencies.
  ///
  /// Uses [Random.secure] for cryptographic randomness.
  /// Format: 8-4-4-4-12 hex characters (standard UUID v4).
  static String generateBatchId() {
    final random = Random.secure();
    final values = List<int>.generate(16, (_) => random.nextInt(256));

    // Set version (4) and variant (1) bits per RFC 4122
    values[6] = (values[6] & 0x0f) | 0x40;
    values[8] = (values[8] & 0x3f) | 0x80;

    final hex = values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  /// Stop listening to connectivity changes.
  ///
  /// Does not cancel any in-flight sync. Call [dispose] to fully clean up.
  void stop() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    _enqueueSubscription?.cancel();
    _enqueueSubscription = null;
    _enqueueDebounce?.cancel();
    _enqueueDebounce = null;
    _stepUpSubscription?.cancel();
    _stepUpSubscription = null;
  }

  /// Release all resources held by this executor.
  ///
  /// Stops connectivity listening and closes the result stream.
  void dispose() {
    stop();
    _resultController.close();
  }
}
