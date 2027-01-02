import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:provider/provider.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/auth_interceptor.dart';
import 'package:wereda_connect/core/network/data_usage_auth_binding.dart';
import 'package:wereda_connect/core/network/data_usage_interceptor.dart';
import 'package:wereda_connect/core/network/data_usage_tracker.dart';
import 'package:wereda_connect/core/routing/app_router.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_queue_web.dart'
    show SyncPlatformInterceptor;
import 'package:wereda_connect/core/auth/token_refresh.dart';
import 'package:wereda_connect/core/auth/web_test_auth_seam.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/conflict_resolution/data/services/conflict_notification_service.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/bloc/conflict_bloc.dart';
import 'package:wereda_connect/features/contact/lite_session_watcher.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_bloc.dart';
import 'package:wereda_connect/features/live_trip/domain/check_in_engine.dart';
import 'package:wereda_connect/features/listing_report/data/web_listing_report_repository.dart';
import 'package:wereda_connect/features/listing_report/domain/base_listing_report_repository.dart';
import 'package:wereda_connect/features/live_trip/sign_out_forgetter.dart';
import 'package:wereda_connect/features/live_trip/web_check_in_engine.dart';
import 'package:wereda_connect/features/onboarding/bloc/onboarding_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/user_block/data/web_user_block_repository.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';
import 'package:wereda_connect/shared/providers/language_provider.dart';
import 'package:wereda_connect/shared/providers/settings_provider.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/theme/signed_in_role.dart';

// Conditional import: native runner on mobile, stub on web
import 'package:wereda_connect/app/run_mobile.dart'
    if (dart.library.html) 'package:wereda_connect/app/run_mobile_web.dart';

// Web-only repositories
import 'package:wereda_connect/features/buyer/data/repositories/web_buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/services/web_matching_service.dart';
import 'package:wereda_connect/features/crop_listing/data/repositories/web_crop_listing_repository.dart';
import 'package:wereda_connect/features/delivery_verification/data/repositories/web_delivery_repository.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/dropoff_handoff_store.dart';
import 'package:wereda_connect/features/escrow_payment/data/repositories/web_escrow_repository.dart';
import 'package:wereda_connect/features/live_trip/data/repositories/web_track_repository.dart';
import 'package:wereda_connect/features/live_trip/domain/repositories/base_track_repository.dart';
import 'package:wereda_connect/features/messaging/data/repositories/web_message_repository.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_bloc.dart';
import 'package:wereda_connect/features/notifications/data/web_notification_repository.dart';
import 'package:wereda_connect/features/notifications/domain/base_notification_repository.dart';
import 'package:wereda_connect/features/order/data/repositories/web_order_repository.dart';
import 'package:wereda_connect/features/rating/data/repositories/web_rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/features/reputation/data/reputation_repository.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/web_trip_listing_repository.dart';
import 'package:wereda_connect/features/account/data/repositories/web_profile_repository.dart';
import 'package:wereda_connect/features/account/domain/profile_edit.dart';

Future<void> main() async {
  if (kIsWeb) usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();

  if (!Environment.isApiConfigured) {
    debugPrint(
      '[WeredaConnect] WARNING: API_BASE_URL and Cognito credentials not '
      'provided via --dart-define. Online features will be unavailable.',
    );
  }

  // Initialize data usage tracker
  final dataUsageTracker = DataUsageTracker();
  await dataUsageTracker.initialize();

  // Initialize API client (no cert pinning on web)
  ApiClient().initialize(
    // Requests are metered after AuthInterceptor (sees the bearer token),
    // responses before it (see DataUsageInterceptor.responses). On web every
    // /sync operation names the web platform before it is metered (GCR-02);
    // the phone's queue names its own when it builds the batch.
    interceptors: [
      if (kIsWeb) SyncPlatformInterceptor(),
      DataUsageInterceptor.requests(dataUsageTracker),
    ],
  );

  // Wire AuthInterceptor for automatic token injection and 401 refresh.
  const secureStorage = FlutterSecureStorage();

  // Shares the API client's HTTP adapter, so the refresh token travels over
  // the same pinned connection as every other API call (MOB-02).
  final refreshDio = buildRefreshDio(
    ApiClient().dio,
    interceptors: [DataUsageInterceptor(dataUsageTracker)],
  );

  // Shared refresh callback: persists the new tokens, restarts the 48h
  // offline session clock, and signs the user out (SessionSignals) when the
  // server rejects the refresh token.
  final authInterceptor = AuthInterceptor(
    storage: secureStorage,
    dio: ApiClient().dio,
    retryInterceptors: [DataUsageInterceptor(dataUsageTracker)],
    refreshTokenCallback: buildRefreshTokenCallback(
      refreshDio: refreshDio,
      storage: secureStorage,
    ),
    // FUP-96: on web every tab shares the stored session, so each bearer is
    // checked against the account this tab is signed in as. One app per
    // device on mobile: no check.
    sessionSubject: kIsWeb ? () => _webAuthBloc?.sessionSubject : null,
  );
  ApiClient().dio.interceptors.insert(0, authInterceptor);
  ApiClient()
      .dio
      .interceptors
      .insert(0, DataUsageInterceptor.responses(dataUsageTracker));

  // Initialize language and settings providers
  final languageProvider = LanguageProvider();
  await languageProvider.initialize();

  final settingsProvider = SettingsProvider();
  await settingsProvider.initialize();

  // Error boundary
  FlutterError.onError = (FlutterErrorDetails details) {
    if (kDebugMode) {
      FlutterError.dumpErrorToConsole(details);
    }
  };

  if (kIsWeb) {
    await _runWeb(
      secureStorage: secureStorage,
      dataUsageTracker: dataUsageTracker,
      languageProvider: languageProvider,
      settingsProvider: settingsProvider,
    );
  } else {
    await runMobile(
      secureStorage: secureStorage,
      dataUsageTracker: dataUsageTracker,
      languageProvider: languageProvider,
      settingsProvider: settingsProvider,
    );
  }
}

// ─── Web initialization ────────────────────────────────────────────

/// The web tab's AuthBloc, once [_runWeb] created it (FUP-96).
AuthBloc? _webAuthBloc;

Future<void> _runWeb({
  required FlutterSecureStorage secureStorage,
  required DataUsageTracker dataUsageTracker,
  required LanguageProvider languageProvider,
  required SettingsProvider settingsProvider,
}) async {
  // No Isar, no SyncWorker, no cert pinning, no lifecycle observer on web
  // T-3: an explicit logout or a deleted account also drops the trucker's
  // kept drop-off handoffs (browser storage on web); a lapsed session keeps
  // them.
  final authBloc = AuthBloc(
    forgetTrackSnapshots: signOutForgetter(SecureDropoffHandoffStore()),
    // SIM-37: after a sign-in, show the profile's saved language unless the
    // user picked one on this device.
    applyProfileLanguage: languageProvider.applyProfileLanguage,
  )..add(const AuthCheckRequested());
  _webAuthBloc = authBloc;
  // F-37: production-gated test auth seam for e2e (no-op in prod builds).
  registerWebTestAuthSeam(authBloc);
  bindDataUsageToAuth(dataUsageTracker, authBloc);
  final api = ApiClient();
  // WC-281: in Lite the block list is read once per session and another
  // user's revealed numbers are dropped (no-op in the full app).
  final userBlocks = WebUserBlockRepository(api: api);
  watchLiteSession(
    authBloc.stream,
    blocks: userBlocks,
    initial: authBloc.state,
  );
  // LT-08: a trucker on web checks in while the page is visible.
  final checkInEngine = buildWebCheckInEngine(
    api: api,
    authBloc: authBloc,
    languageProvider: languageProvider,
  );

  // One router for the app's life. It used to be built inside the language
  // Consumer below, so every language change made a new router that started
  // again at Home (BUG-24).
  final router = createWebRouter(authBloc);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: languageProvider),
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProvider.value(value: dataUsageTracker),
        // No Isar on web: matching/browse query the API directly, so there is
        // nothing to pull into a local cache. Screens read this as null.
        Provider<MarketplaceSync?>.value(value: null),
        // ESC-21: the order-event inbox (bell), kept for the session.
        Provider<BaseNotificationRepository>.value(
          value: WebNotificationRepository(api: api),
        ),
        // LT-08: the trucker's check-in engine (trip screens, LT-09).
        Provider<CheckInEngine?>.value(value: checkInEngine),
        // LT-11: where the truck of a delivery is (the live trip screens);
        // the last answer per delivery is kept in localStorage.
        Provider<BaseTrackRepository>.value(
          value: WebTrackRepository(api: api),
        ),
        // FUP-67: a buyer's listing report goes straight to /sync on web.
        Provider<BaseListingReportRepository>.value(
          value: WebListingReportRepository(api: api),
        ),
        // WC-281: a block or unblock goes straight to /sync on web.
        Provider<BaseUserBlockRepository>.value(
          value: userBlocks,
        ),
        // ESC-31: the signed-in farmer's or trucker's own reputation (HTTP,
        // with the last answer kept in localStorage).
        Provider<ReputationRepository>.value(
          value: ReputationRepository(api: api),
        ),
        // SIM-56: a profile edit goes straight to /sync on web.
        Provider<BaseProfileRepository>.value(
          value: WebProfileRepository(api: api),
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<OnboardingBloc>(create: (_) => OnboardingBloc()),
          BlocProvider<CropListingBloc>(
            create: (_) => CropListingBloc(
              repository: WebCropListingRepository(api: api),
            ),
          ),
          BlocProvider<TripListingBloc>(
            create: (_) => TripListingBloc(
              repository: WebTripListingRepository(api: api),
            ),
          ),
          BlocProvider<DeliveryBloc>(
            create: (_) => DeliveryBloc(
              repository: WebDeliveryRepository(api: api),
              scanCheckIns: checkInEngine,
            ),
          ),
          BlocProvider<OrderBloc>(
            create: (_) => OrderBloc(
              repository: WebOrderRepository(api: api),
            ),
          ),
          BlocProvider<BuyerIntentBloc>(
            create: (_) => BuyerIntentBloc(
              repository: WebBuyerIntentRepository(api: api),
              matchingService: WebMatchingService(api: api),
            ),
          ),
          // RatingBloc + InboxBloc are required by the home/detail screens; without
          // them this web bootstrap crashed with ProviderNotFoundException (they are
          // present in main_web.dart — keep the two trees in sync).
          BlocProvider<RatingBloc>(
            create: (_) => RatingBloc(
              repository: WebRatingRepository(api: api),
            ),
          ),
          BlocProvider<InboxBloc>(
            create: (_) => InboxBloc(
              repository: WebMessageRepository(api: api),
            ),
          ),
          BlocProvider<ConflictBloc>(
            create: (_) => ConflictBloc(
              notificationService: ConflictNotificationService(),
            ),
          ),
          BlocProvider<EscrowBloc>(
            create: (_) => EscrowBloc(
              repository: WebEscrowRepository(api: api),
            ),
          ),
        ],
        child: Consumer<LanguageProvider>(
          builder: (context, langProvider, child) {
            // The whole app wears the signed-in role's colours.
            final role = watchSignedInRole(context);
            return MaterialApp.router(
              title: Environment.appTitle,
              locale: langProvider.locale,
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
              routerConfig: router,
            );
          },
        ),
      ),
    ),
  );
}
