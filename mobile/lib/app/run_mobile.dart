import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import 'package:wereda_connect/core/auth/offline_auth_cache.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/contact_phone_purge.dart';
import 'package:wereda_connect/core/database/isar_service.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/data_usage_auth_binding.dart';
import 'package:wereda_connect/core/network/data_usage_tracker.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/sync/conflict_resolver.dart';
import 'package:wereda_connect/core/sync/dropoff_check_in_preflight.dart';
import 'package:wereda_connect/core/sync/isar_marketplace_sync.dart';
import 'package:wereda_connect/core/sync/lite_queue_rules.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/core/sync/sync_worker.dart';
import 'package:wereda_connect/core/notifications/push_notification_service.dart';
import 'package:wereda_connect/core/sync/user_block_rules.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/screens/auth_gate.dart';
import 'package:wereda_connect/features/buyer/data/repositories/buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_event_logger.dart';
import 'package:wereda_connect/features/buyer/domain/services/matching_service.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/conflict_resolution/data/services/conflict_notification_service.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/bloc/conflict_bloc.dart';
import 'package:wereda_connect/features/contact/lite_session_watcher.dart';
import 'package:wereda_connect/features/crop_listing/data/repositories/crop_listing_repository.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_sync_preflight.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/delivery_photo_attached.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/delivery_photo_sync_preflight.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/data/repositories/delivery_repository.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/dropoff_handoff_store.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/escrow_payment/data/repositories/escrow_repository.dart';
import 'package:wereda_connect/features/escrow_payment/data/services/escrow_sync_service.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_bloc.dart';
import 'package:wereda_connect/features/listing_report/data/listing_report_repository.dart';
import 'package:wereda_connect/features/listing_report/domain/base_listing_report_repository.dart';
import 'package:wereda_connect/features/account/data/repositories/profile_repository.dart';
import 'package:wereda_connect/features/account/domain/profile_edit.dart';
import 'package:wereda_connect/features/live_trip/check_in_engine_binding.dart';
import 'package:wereda_connect/features/live_trip/check_in_notice.dart';
import 'package:wereda_connect/features/live_trip/data/geolocator_location_source.dart';
import 'package:wereda_connect/features/live_trip/data/location_ping_repository.dart';
import 'package:wereda_connect/features/live_trip/data/prefs_sharing_state_store.dart';
import 'package:wereda_connect/features/live_trip/data/repositories/track_repository.dart';
import 'package:wereda_connect/features/live_trip/data/repository_trip_progress_reader.dart';
import 'package:wereda_connect/features/live_trip/domain/check_in_engine.dart';
import 'package:wereda_connect/features/live_trip/domain/repositories/base_track_repository.dart';
import 'package:wereda_connect/features/live_trip/sign_out_forgetter.dart';
import 'package:wereda_connect/features/notifications/data/notification_repository.dart';
import 'package:wereda_connect/features/notifications/domain/base_notification_repository.dart';
import 'package:wereda_connect/features/onboarding/bloc/onboarding_bloc.dart';
import 'package:wereda_connect/features/order/data/repositories/order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/open_order_detail.dart';
import 'package:wereda_connect/features/messaging/data/isar_conversation_context_resolver.dart';
import 'package:wereda_connect/features/messaging/data/repositories/message_repository.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_event.dart';
import 'package:wereda_connect/features/messaging/presentation/open_notified_conversation.dart';
import 'package:wereda_connect/features/messaging/presentation/widgets/message_arrival_listener.dart';
import 'package:wereda_connect/features/rating/data/repositories/rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/features/reputation/data/reputation_repository.dart';
import 'package:wereda_connect/features/reputation/presentation/screens/my_reputation_screen.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/user_block/data/user_block_repository.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';
import 'package:wereda_connect/shared/providers/language_provider.dart';
import 'package:wereda_connect/shared/providers/settings_provider.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/theme/signed_in_role.dart';

Future<void> runMobile({
  required FlutterSecureStorage secureStorage,
  required DataUsageTracker dataUsageTracker,
  required LanguageProvider languageProvider,
  required SettingsProvider settingsProvider,
}) async {
  // Initialize Isar before runApp.
  //
  // KeyIntegrityFailure means the persisted AES key didn't match its
  // HMAC tag (tampering, cross-device backup-restore, firmware corruption).
  // IsarService.initialize() has already wiped both secure-storage entries
  // and reset FieldEncryptor by the time we get here. The next initialize()
  // call will land in the fresh-key branch, so we retry once. If the user
  // had local-only data, it's now gone — they'll need to re-sync from the
  // server. The auth gate handles the relogin flow.
  try {
    await IsarService.instance.initialize();
  } on KeyIntegrityFailure catch (e) {
    debugPrint('[runMobile] KeyIntegrityFailure on first init: $e — '
        'retrying after wipe (fresh-key path).');
    // S6-01 will route this to Sentry as a security-relevant event.
    await IsarService.instance.initialize();
  }

  // Connectivity monitor
  final connectivityMonitor = ConnectivityMonitor(dio: ApiClient().dio);

  // Escrow sync service
  final escrowSyncService = EscrowSyncService(
    isar: IsarService.instance.db,
    apiClient: ApiClient(),
    connectivityMonitor: connectivityMonitor,
  );
  // Lite (WC-281) has no escrow: the service is built, because the app's
  // providers hand it out, but it never listens and so never posts to
  // `/escrow/*`.
  if (!Environment.lite) escrowSyncService.startListening();

  // Conflict notification service
  final conflictNotificationService = ConflictNotificationService();

  // SyncQueue + SyncExecutor + SyncWorker
  final syncQueue = SyncQueue(IsarService.instance.db);

  try {
    await syncQueue.migrateBadTripSyncData();
  } on Object catch (e) {
    debugPrint('[SYNC] migration failed (non-fatal): $e');
  }

  // FUP-18: older builds queued a `cropListing` op on delivery create and
  // confirm that the server cannot route; it was resent on every reconnect.
  try {
    await syncQueue.dropLegacyCropListingOperations();
  } on Object catch (e) {
    debugPrint('[SYNC] legacy cropListing cleanup failed (non-fatal): $e');
  }

  // ESC-48: drop counterpart phone numbers cached by earlier versions. In
  // Lite too: a number the buyer revealed is kept in its own store
  // (RevealedContactStore), never in the listing, trip or message rows this
  // clears.
  try {
    await ContactPhonePurge.run(
      IsarService.instance.db,
      currentUserId: await secureStorage.read(key: AuthBloc.currentUserIdKey),
    );
  } on Object catch (e) {
    debugPrint('[DB] contact phone purge failed (non-fatal): $e');
  }

  // WC-281: Lite installs over the full app (same application id), so the
  // queue may hold deliveries, handoffs, check-ins and payments the Lite
  // server has no route for. They are removed before the first sync.
  if (Environment.lite) {
    try {
      await syncQueue.dropOperationsOfTypes(liteUnsupportedEntityTypes);
    } on Object catch (e) {
      debugPrint('[SYNC] Lite queue cleanup failed (non-fatal): $e');
    }
  }

  // Download side of sync: pulls the shared marketplace (all active crops +
  // open trips) into Isar so a Buyer's browse and "Find matches" have data.
  // The upload-only SyncWorker never fetches other users' data. Null on web.
  // Built before the executor, which undoes refused order changes through it.
  final marketplaceSync = IsarMarketplaceSync(
    api: ApiClient(),
    isar: IsarService.instance.db,
    getCurrentUserId: () => secureStorage.read(key: AuthBloc.currentUserIdKey),
  );

  // LT-08: the trucker's check-in engine (where the truck is after pickup).
  // Built before the executor, which tells it when the server ended sharing
  // for a trip or refused a pickup for good.
  // T-3: the trucker's kept drop-off handoffs, dropped as a trip's
  // deliveries are seen done, and all of them on an explicit logout or a
  // deleted account (the AuthBloc's signOutForgetter below), never when a
  // session lapsed.
  final dropoffHandoffs = SecureDropoffHandoffStore();
  final checkInEngine = CheckInEngine(
    pings: LocationPingRepository(
      isar: IsarService.instance.db,
      syncQueue: syncQueue,
    ),
    location: GeolocatorLocationSource(),
    trips: RepositoryTripProgressReader(
      deliveries: DeliveryRepository(
        isar: IsarService.instance.db,
        syncQueue: syncQueue,
      ),
      trips: TripListingRepository(
        isar: IsarService.instance.db,
        syncQueue: syncQueue,
      ),
      handoffs: dropoffHandoffs,
    ),
    states: PrefsSharingStateStore(),
    notice: () => checkInNoticeFor(languageProvider.locale),
  );

  final cropPhotoPreflight =
      CropPhotoSyncPreflight(isar: IsarService.instance.db);
  final deliveryPhotoPreflight = DeliveryPhotoSyncPreflight(
    saveData: syncQueue.replaceData,
    // A photo waits for its delivery's own create; once nothing of the
    // delivery waits on the phone, an unknown delivery ends the wait.
    deliveryOpsOpen: (deliveryId) =>
        syncQueue.hasOpenOperationsFor('delivery', deliveryId),
    onAttached:
        DeliveryPhotoAttachedCleanup(isar: IsarService.instance.db).call,
  );
  // FUP-336: a drop-off check-in waits for its arrival photo.
  final dropoffCheckInPreflight = DropoffCheckInSyncPreflight(
    waiting: syncQueue.hasWaitingOperationsFor,
  );
  // FUP-315: a profile edit refused for good puts the server's profile back
  // on the phone and in the session, which the AuthBloc below holds.
  final profileRepository =
      ProfileRepository(syncQueue: syncQueue, api: ApiClient());
  late final AuthBloc authBloc;
  // WC-281: the executor undoes a block or unblock the server refuses. The
  // list lives in the device's preferences, so this instance and the one
  // the screens read share it.
  final userBlockRepository =
      UserBlockRepository(syncQueue: syncQueue, api: ApiClient());
  final syncExecutor = SyncExecutor(
    syncQueue: syncQueue,
    connectivityMonitor: connectivityMonitor,
    dio: ApiClient().dio,
    clientId: 'mobile-${DateTime.now().millisecondsSinceEpoch}',
    conflictResolver: ConflictResolver(IsarService.instance.db),
    conflictNotificationService: conflictNotificationService,
    getCurrentUserId: () => secureStorage.read(key: AuthBloc.currentUserIdKey),
    // KYC gate rejected a payment submission: put the local order back to
    // `accepted` so the buyer can pay again after verifying with Fayda.
    onKycRequired: (operation, message) async {
      if (operation.entityType != 'order') return;
      await OrderRepository(
        isar: IsarService.instance.db,
        syncQueue: syncQueue,
      ).revertRejectedPaymentSubmission(
        operation.entityId,
        sentData: operation.data,
      );
    },
    // Any other permanent order rejection: server wins, the local order goes
    // back to the server's view (sync-protocol.md 1.10.0); so do refused
    // deliveries, crop listings and trips (1.11.0, 1.12.0, 1.17.0), a
    // refused profile edit (1.72.0, FUP-315), and a refused rating is
    // removed (1.78.0, FUP-546; not a not-delivered one the executor keeps
    // through ratingAwaitsDelivery below).
    onPermanentRejection: (operation, message) async {
      if (operation.entityType == userProfileEntityType) {
        await profileRepository.revertRefusedEdit(
          operation.entityId,
          apply: (values) =>
              _showServerProfile(authBloc, operation.entityId, values),
        );
        return;
      }
      // WC-281: a refused block or unblock is undone on the device.
      if (operation.entityType == userBlockEntityType) {
        final userId = await secureStorage.read(key: AuthBloc.currentUserIdKey);
        if (userId == null || userId.isEmpty) return;
        await userBlockRepository.revertRefused(
          userId: userId,
          otherUserId: operation.entityId,
          blocked: operation.action == 'create',
        );
        return;
      }
      await marketplaceSync.revertRejected(operation, message);
    },
    // LT-08: LOCATION_SHARING_ENDED stops sharing for the trip; a pickup
    // refused for good drops the trip's waiting check-ins.
    onLocationSharingEnded: checkInEngine.onSharingEnded,
    onPickupRejected: checkInEngine.onPickupRejected,
    // A crop listing's create waits until its photos are in the incoming
    // bucket (crop-listing-api.md 1.6.0); a handoff photo's attach waits
    // until the photo is in the uploads bucket (FRD-12); a drop-off check-in
    // waits for its arrival photo to be attached (FUP-336). Each answers true
    // for the others' operations.
    preflight: (operation) async =>
        await cropPhotoPreflight(operation) &&
        await deliveryPhotoPreflight(operation) &&
        await dropoffCheckInPreflight(operation),
    // FRD-12: an attached handoff photo's file is deleted from the phone.
    onOperationSynced: deliveryPhotoPreflight.onSynced,
    // FUP-406: a handoff photo whose upload expired before its attach goes
    // up once more while the phone keeps the file.
    recoverRefused: deliveryPhotoPreflight.uploadAgainIfMissing,
    // FUP-546: a rating refused as not delivered is retried, not removed,
    // while this phone holds that its order is or is about to be delivered.
    ratingAwaitsDelivery: marketplaceSync.ratingAwaitsDelivery,
  );
  final syncWorker = SyncWorker(
    executor: syncExecutor,
    syncQueue: syncQueue,
    // BUG-32: early retries after a sync that could not reach the server.
    connectivityMonitor: connectivityMonitor,
  );
  syncWorker.start();

  // Configure image cache for 2GB RAM devices
  imageCache.maximumSize = 50;
  imageCache.maximumSizeBytes = 50 * 1024 * 1024;

  if (kDebugMode) {
    debugPrint('WeredaConnect debug mode enabled');
  }

  // AuthBloc with Isar for offline data cleanup on logout
  authBloc = AuthBloc(
    isar: IsarService.instance.isInitialized ? IsarService.instance.db : null,
    // Logout asks the server to stop pushing to this device's FCM token.
    pushTokenProvider: PushNotificationService.currentToken,
    // A deleted account drops the token on the device too.
    pushTokenDeleter: PushNotificationService.deleteToken,
    forgetTrackSnapshots: signOutForgetter(dropoffHandoffs),
    // SIM-37: after a sign-in, show the profile's saved language unless the
    // user picked one on this device.
    applyProfileLanguage: languageProvider.applyProfileLanguage,
  )..add(const AuthCheckRequested());
  bindDataUsageToAuth(dataUsageTracker, authBloc);
  // LT-08: only a signed-in trucker shares; a sign out stops the service.
  CheckInEngineBinding(engine: checkInEngine, authBloc: authBloc).attach();

  // SIM-37: when the user changes language in Settings, sync the choice to the
  // server profile so it follows them to other devices. Offline-first: the
  // op is queued and retried. No-op until the user is authenticated.
  languageProvider.onLanguageChanged = (languageCode) async {
    final state = authBloc.state;
    if (state is! AuthAuthenticated) return;
    try {
      await syncQueue.enqueue(
        userId: state.userId,
        entityType: 'user',
        entityId: state.userId,
        action: 'update',
        data: jsonEncode({'preferredLanguage': languageCode}),
        operationId: const Uuid().v4(),
      );
    } on DuplicateOperationException {
      // Same choice re-queued within the same millisecond; already pending.
    } on SyncQueueFullException {
      // Best effort: the preference re-syncs on the next change.
    }
  };

  // Lifecycle observer for resource cleanup
  WidgetsBinding.instance.addObserver(
    _AppLifecycleObserver(authBloc: authBloc, syncWorker: syncWorker),
  );
  // WC-281: in Lite the block list is read once per session and another
  // user's revealed numbers are dropped (no-op in the full app).
  watchLiteSession(
    authBloc.stream,
    blocks: userBlockRepository,
    initial: authBloc.state,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: languageProvider),
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProvider.value(value: dataUsageTracker),
      ],
      child: WeredaConnectApp(
        authBloc: authBloc,
        connectivityMonitor: connectivityMonitor,
        escrowSyncService: escrowSyncService,
        conflictNotificationService: conflictNotificationService,
        syncQueue: syncQueue,
        syncExecutor: syncExecutor,
        syncWorker: syncWorker,
        marketplaceSync: marketplaceSync,
        checkInEngine: checkInEngine,
      ),
    ),
  );
}

/// FUP-315: after a refused profile edit, the phone's copy of [userId]'s
/// profile and the signed-in session take the server's [values], as the edit
/// screen applies a server read.
Future<void> _showServerProfile(
  AuthBloc authBloc,
  String userId,
  ProfileValues values,
) async {
  final auth = authBloc.state;
  await OfflineAuthCache().updateProfile(
    userId: userId,
    phoneNumber: auth is AuthAuthenticated ? auth.phoneNumber ?? '' : '',
    displayName: values.displayName,
    woreda: values.woreda,
    buyerType: values.buyerType,
    companyName: values.companyName,
  );
  authBloc.add(
    AuthProfileChanged(
      userId: userId,
      userName: values.displayName,
      woreda: values.woreda,
    ),
  );
}

class _AppLifecycleObserver extends WidgetsBindingObserver {
  _AppLifecycleObserver({required this.authBloc, required this.syncWorker});

  final AuthBloc authBloc;
  final SyncWorker syncWorker;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      imageCache.clear();
      imageCache.clearLiveImages();
    } else if (state == AppLifecycleState.resumed) {
      syncWorker.onAppResumed();
    }
  }
}

class WeredaConnectApp extends StatelessWidget {
  /// The root navigator, so a tapped push can open an order (ESC-21) or a
  /// conversation (FUP-90).
  static final navigatorKey = GlobalKey<NavigatorState>();

  final AuthBloc authBloc;
  final ConnectivityMonitor connectivityMonitor;
  final EscrowSyncService escrowSyncService;
  final ConflictNotificationService conflictNotificationService;
  final SyncQueue syncQueue;
  final SyncExecutor syncExecutor;
  final SyncWorker syncWorker;

  /// Download side of sync. Optional so widget/smoke tests can build the app
  /// without triggering network pulls; `runMobile` always supplies it.
  final MarketplaceSync? marketplaceSync;

  /// The trucker's check-in engine (LT-08). Optional for the same reason;
  /// `runMobile` always supplies it.
  final CheckInEngine? checkInEngine;

  const WeredaConnectApp({
    required this.authBloc,
    required this.connectivityMonitor,
    required this.escrowSyncService,
    required this.conflictNotificationService,
    required this.syncQueue,
    required this.syncExecutor,
    required this.syncWorker,
    this.marketplaceSync,
    this.checkInEngine,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ConnectivityMonitor>(
          create: (_) => connectivityMonitor,
          dispose: (_, monitor) => monitor.dispose(),
        ),
        Provider<EscrowSyncService>(
          create: (_) => escrowSyncService,
          dispose: (_, service) => service.dispose(),
        ),
        Provider<ConflictNotificationService>(
          create: (_) => conflictNotificationService,
          dispose: (_, service) => service.dispose(),
        ),
        Provider<SyncQueue>(
          create: (_) => syncQueue,
          dispose: (_, queue) => queue.dispose(),
        ),
        Provider<SyncExecutor>(
          create: (_) => syncExecutor,
          dispose: (_, executor) => executor.dispose(),
        ),
        Provider<SyncWorker>(
          create: (_) => syncWorker,
          dispose: (_, worker) => worker.dispose(),
        ),
        // Exposed so non-BLoC screens (e.g. crop detail's suggested trips)
        // can refresh the marketplace cache before reading it. Null on web.
        Provider<MarketplaceSync?>.value(value: marketplaceSync),
        // LT-08: the trucker's check-in engine (trip screens, LT-09).
        Provider<CheckInEngine?>.value(value: checkInEngine),
        // ESC-21: the order-event inbox (bell), kept in Isar.
        Provider<BaseNotificationRepository>(
          create: (_) => NotificationRepository(
            isar: IsarService.instance.db,
            api: ApiClient(),
          ),
        ),
        // LT-11: where the truck of a delivery is (the live trip screens);
        // the last answer per delivery is kept for offline display.
        Provider<BaseTrackRepository>(
          create: (_) => TrackRepository(
            api: ApiClient(),
            connectivity: connectivityMonitor,
          ),
        ),
        // FUP-67: a buyer's listing report is queued and sent by the sync
        // queue, so a report made offline goes out later.
        Provider<BaseListingReportRepository>(
          create: (_) => ListingReportRepository(syncQueue: syncQueue),
        ),
        // WC-281: a block or unblock is queued and sent by the sync queue,
        // so one made offline goes out later.
        Provider<BaseUserBlockRepository>(
          create: (_) =>
              UserBlockRepository(syncQueue: syncQueue, api: ApiClient()),
        ),
        // ESC-31: the signed-in farmer's or trucker's own reputation (HTTP,
        // with the last answer kept on the phone for offline reading).
        Provider<ReputationRepository>(
          create: (_) => ReputationRepository(api: ApiClient()),
        ),
        // SIM-56: a profile edit is queued and sent by the sync queue, so an
        // edit made offline goes out later.
        Provider<BaseProfileRepository>(
          create: (_) =>
              ProfileRepository(syncQueue: syncQueue, api: ApiClient()),
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(
            value: authBloc,
          ),
          BlocProvider<OnboardingBloc>(
            create: (_) => OnboardingBloc(),
          ),
          BlocProvider<CropListingBloc>(
            create: (_) => CropListingBloc(
              repository: CropListingRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
              ),
              marketplaceSync: marketplaceSync,
            ),
          ),
          BlocProvider<TripListingBloc>(
            create: (_) => TripListingBloc(
              repository: TripListingRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
              ),
              marketplaceSync: marketplaceSync,
            ),
          ),
          BlocProvider<DeliveryBloc>(
            create: (_) => DeliveryBloc(
              repository: DeliveryRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
              ),
              marketplaceSync: marketplaceSync,
              scanCheckIns: checkInEngine,
            ),
          ),
          BlocProvider<OrderBloc>(
            create: (_) => OrderBloc(
              repository: OrderRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
                // FUP-285: only the signed-in user's queued check-ins show.
                currentUserId: () async => switch (authBloc.state) {
                  AuthAuthenticated(:final userId) => userId,
                  _ => null,
                },
              ),
              marketplaceSync: marketplaceSync,
            ),
          ),
          BlocProvider<BuyerIntentBloc>(
            create: (_) => BuyerIntentBloc(
              repository: BuyerIntentRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
                // SIM-56: My Requests reads the server's copy back.
                api: ApiClient(),
              ),
              matchingService: MatchingService(
                isar: IsarService.instance.db,
              ),
              marketplaceSync: marketplaceSync,
              eventLogger: MatchEventLogger(syncQueue: syncQueue),
            ),
          ),
          BlocProvider<RatingBloc>(
            create: (_) => RatingBloc(
              repository: RatingRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
                apiClient: ApiClient(),
              ),
            ),
          ),
          // In-app chat. InboxBloc is app-global (drives the unread badge and
          // exposes the repository); per-thread ConversationBloc is route-scoped.
          BlocProvider<InboxBloc>(
            create: (_) => InboxBloc(
              repository: MessageRepository(
                isar: IsarService.instance.db,
                syncQueue: syncQueue,
                apiClient: ApiClient(),
              ),
              contextResolver: IsarConversationContextResolver(
                isar: IsarService.instance.db,
              ),
            ),
          ),
          BlocProvider<ConflictBloc>(
            create: (context) => ConflictBloc(
              notificationService: context.read<ConflictNotificationService>(),
            ),
          ),
          BlocProvider<EscrowBloc>(
            create: (context) => EscrowBloc(
              repository: EscrowRepository(
                isar: IsarService.instance.db,
                apiClient: ApiClient(),
                connectivityMonitor: context.read<ConnectivityMonitor>(),
              ),
            ),
          ),
        ],
        child: Consumer<LanguageProvider>(
          builder: (context, languageProvider, child) {
            // The whole app wears the signed-in role's colours.
            final role = watchSignedInRole(context);
            return MaterialApp(
              navigatorKey: navigatorKey,
              title: Environment.appTitle,
              locale: languageProvider.locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                FallbackMaterialLocalizationsDelegate(),
                GlobalWidgetsLocalizations.delegate,
                FallbackCupertinoLocalizationsDelegate(),
              ],
              supportedLocales: const [
                Locale('en'),
                Locale('am'),
                Locale('om'),
              ],
              theme: AppTheme.light(role: role),
              darkTheme: AppTheme.dark(role: role),
              // Pinned to light until the raw Colors.* sweep makes all
              // screens dark-safe; then a Settings toggle can ship.
              themeMode: ThemeMode.light,
              // The app lock wraps the Navigator so it covers pushed routes
              // (order detail, payment, QR), not just the home screen.
              builder: (context, child) =>
                  AuthAppLock(child: child ?? const SizedBox.shrink()),
              // Register for push once the user is authenticated (all roles
              // receive message alerts). Best-effort: no-ops if FCM isn't set up.
              // A foreground chat push nudges the inbox to pull immediately —
              // MessageArrivalListener then shows the in-app banner, so arrival
              // feels instant instead of waiting for the next 60s poll.
              home: BlocListener<AuthBloc, AuthState>(
                listenWhen: (prev, curr) =>
                    curr is AuthAuthenticated && prev is! AuthAuthenticated,
                listener: (context, state) {
                  // Capture blocs, not context: the callbacks outlive builds.
                  final inbox = context.read<InboxBloc>();
                  final auth = context.read<AuthBloc>();
                  final notifications =
                      context.read<BaseNotificationRepository>();
                  final orders = context.read<OrderBloc>().repository;
                  final reputation = context.read<ReputationRepository>();
                  final sync = marketplaceSync;
                  // ESC-21: an order event pulls the inbox and the order, with
                  // one follow-up like the chat pull. A reputation event
                  // (FUP-205) has no order: it pulls the inbox alone.
                  void pullOrderEvent(String? orderId) {
                    final state = auth.state;
                    if (state is! AuthAuthenticated) return;
                    notifications.pull(state.userId, force: true).ignore();
                    if (orderId != null) sync?.pullOrder(orderId).ignore();
                    Timer(const Duration(seconds: 3), () {
                      final now = auth.state;
                      if (now is AuthAuthenticated) {
                        notifications.pull(now.userId, force: true).ignore();
                      }
                    });
                  }

                  PushNotificationService(api: ApiClient()).init(
                    // FUP-609: an order or reputation push for another
                    // account (a shared phone) neither pulls nor opens.
                    signedInUserId: () => switch (auth.state) {
                      AuthAuthenticated(:final userId) => userId,
                      _ => null,
                    },
                    onOrderPush: pullOrderEvent,
                    onOpenOrder: (orderId) async {
                      final signedIn = auth.state;
                      if (signedIn is! AuthAuthenticated) return;
                      await pullOrderIfMissing(orders, sync, orderId);
                      // Signed out, or another account in, while it read.
                      final now = auth.state;
                      if (now is! AuthAuthenticated ||
                          now.userId != signedIn.userId) {
                        return;
                      }
                      await navigatorKey.currentState
                          ?.push(orderDetailRoute(orders, orderId));
                    },
                    // FUP-205: a tapped reputation push opens My reputation
                    // of the signed-in farmer or trucker (the server sends
                    // these only to the party; buyers have no reputation).
                    onOpenReputation: () {
                      final signedIn = auth.state;
                      if (signedIn is! AuthAuthenticated ||
                          signedIn.role == UserRole.buyer) {
                        return;
                      }
                      navigatorKey.currentState?.push(
                        MaterialPageRoute<void>(
                          builder: (_) => MyReputationScreen(
                            userId: signedIn.userId,
                            repository: reputation,
                          ),
                        ),
                      );
                    },
                    // FUP-90: a tapped chat push opens its thread, only for
                    // the account it was sent to.
                    onOpenConversation: (conversation) async {
                      final signedIn = auth.state;
                      if (signedIn is! AuthAuthenticated) return;
                      final screen = await notifiedConversationScreen(
                        repository: inbox.repository,
                        userId: signedIn.userId,
                        conversation: conversation,
                        requestPull: () =>
                            inbox.add(const InboxPollRequested()),
                      );
                      // Signed out, or another account in, while it read.
                      final now = auth.state;
                      if (screen == null ||
                          now is! AuthAuthenticated ||
                          now.userId != signedIn.userId) {
                        return;
                      }
                      await navigatorKey.currentState?.push(
                        MaterialPageRoute<void>(builder: (_) => screen),
                      );
                    },
                    onMessagePush: () {
                      // A push for the PREVIOUS user can arrive after logout
                      // (tokens aren't deregistered yet) — ignore it.
                      if (auth.state is! AuthAuthenticated) return;
                      inbox.add(const InboxPollRequested());
                      // The pull reads a DynamoDB GSI, which is eventually
                      // consistent — one short follow-up catches a row the
                      // instant pull missed.
                      Timer(const Duration(seconds: 3), () {
                        if (auth.state is AuthAuthenticated) {
                          inbox.add(const InboxPollRequested());
                        }
                      });
                    },
                  );
                },
                child: const MessageArrivalListener(child: AuthGate()),
              ),
            );
          },
        ),
      ),
    );
  }
}
