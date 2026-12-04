import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/auth/models/auth_result.dart';
import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/widgets/step_up_dialog.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_state.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/bloc/conflict_bloc.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/bloc/conflict_state.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_state.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_state.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/widgets/order_card.dart';
import 'package:wereda_connect/features/trip_listing/domain/repositories/base_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/screens/home_screen.dart';
import 'package:wereda_connect/screens/main_navigation.dart';
import 'package:wereda_connect/screens/orders_tab_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';
import 'package:wereda_connect/shared/navigation/role_nav_bar.dart';
import 'package:wereda_connect/shared/navigation/role_navigation.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway_lists.dart';

import '../helpers/self_closing_after_await.dart';
import '../helpers/self_closing_on_answer.dart';

class MockAuthBloc extends Mock implements AuthBloc {}

class MockConflictBloc extends Mock implements ConflictBloc {}

class MockConnectivityMonitor extends Mock implements ConnectivityMonitor {}

class MockOrderBloc extends Mock implements OrderBloc {}

class MockBuyerIntentBloc extends Mock implements BuyerIntentBloc {}

class MockCropListingBloc extends Mock implements CropListingBloc {}

class MockInboxBloc extends Mock implements InboxBloc {}

class MockTripListingBloc extends Mock implements TripListingBloc {}

class MockTripListingRepository extends Mock
    implements BaseTripListingRepository {}

class MockSyncExecutor extends Mock implements SyncExecutor {}

/// Counts its builds: a tab body the create button's folding must not
/// rebuild.
class _CountedBody extends StatelessWidget {
  final ValueNotifier<int> builds;
  final Widget child;

  const _CountedBody({required this.builds, required this.child});

  @override
  Widget build(BuildContext context) {
    builds.value++;
    return child;
  }
}

/// Records each mount of a tab body.
class _MountedBody extends StatefulWidget {
  final RoleTab tab;
  final List<RoleTab> mounts;

  const _MountedBody({required this.tab, required this.mounts});

  @override
  State<_MountedBody> createState() => _MountedBodyState();
}

class _MountedBodyState extends State<_MountedBody> {
  @override
  void initState() {
    super.initState();
    widget.mounts.add(widget.tab);
  }

  @override
  Widget build(BuildContext context) => Text('body ${widget.tab.name}');
}

const _tokens = AuthTokens(
  accessToken: 'a',
  refreshToken: 'r',
  idToken: 'i',
);

/// The phone shell (canvas page M): three tabs and the role's create
/// button in one black bar. Nothing floats over the tab's page any more
/// (LT-01, BUG-27: the floating button covered a tab, then the last
/// card's status chip), so the button covers no tab and no content.
void main() {
  late MockAuthBloc authBloc;
  late MockConflictBloc conflictBloc;
  late MockConnectivityMonitor monitor;

  setUp(() {
    authBloc = MockAuthBloc();
    conflictBloc = MockConflictBloc();
    monitor = MockConnectivityMonitor();
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => conflictBloc.state).thenReturn(const ConflictInitial());
    when(() => conflictBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => monitor.isConnected()).thenAnswer((_) async => true);
    when(() => monitor.onConnectivityChanged)
        .thenAnswer((_) => const Stream.empty());
  });

  Widget buildApp(
    UserRole role, {
    Locale locale = const Locale('en'),
    // A tab's body; the default stand-in where it returns null.
    Widget? Function(RoleTab tab)? tabBody,
  }) {
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(userId: 'u-1', tokens: _tokens, role: role),
    );
    return Provider<ConnectivityMonitor>.value(
      value: monitor,
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<ConflictBloc>.value(value: conflictBloc),
        ],
        child: MaterialApp(
          theme: AppTheme.light(role: role),
          locale: locale,
          // The app's delegates: Material has no om, so it falls back.
          localizationsDelegates: const [
            AppLocalizations.delegate,
            FallbackMaterialLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
            FallbackCupertinoLocalizationsDelegate(),
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MainNavigation(
            tabBodyBuilder: (tab) =>
                tabBody?.call(tab) ?? Center(child: Text('body ${tab.name}')),
          ),
        ),
      ),
    );
  }

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder tabItem(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;

  // The create verb's full name: its semantics label and tooltip.
  const createNames = {
    UserRole.farmer: 'Sell Crops',
    UserRole.trucker: 'Post Trip',
    UserRole.buyer: 'New Buying Intent',
  };

  // The one word the bar shows.
  const createWords = {
    UserRole.farmer: 'Sell',
    UserRole.trucker: 'Post Trip',
    UserRole.buyer: 'Buy',
  };

  const tabLabels = {
    RoleTab.home: 'Home',
    RoleTab.myCrops: 'My Crops',
    RoleTab.myTrips: 'My Trips',
    RoleTab.market: 'Market',
    RoleTab.orders: 'Orders',
    RoleTab.deliveries: 'Deliveries',
  };

  final createButton = find.byType(RoleCreateButton);

  /// The create button's word, folded shut (width 0) or showing.
  double createWordWidth(WidgetTester tester) => tester
      .getSize(
        find.descendant(of: createButton, matching: find.byType(ClipRect)),
      )
      .width;

  for (final role in UserRole.values) {
    testWidgets('${role.name}: lands on the first tab of three',
        (tester) async {
      useSize(tester, const Size(390, 844));
      await tester.pumpWidget(buildApp(role));
      await tester.pumpAndSettle();

      final tabs = tabsForRole(role);
      expect(tabs, hasLength(3));
      expect(find.byType(RoleNavItem), findsNWidgets(3));
      expect(
        tester
            .widgetList<RoleNavItem>(find.byType(RoleNavItem))
            .map((item) => item.label),
        [for (final tab in tabs) tabLabels[tab]],
      );
      // A buyer has no Home: Deliveries is where they land.
      expect(find.text('body ${tabs.first.name}'), findsOneWidget);
      expect(
        tester.widget<RoleNavItem>(find.byType(RoleNavItem).first).selected,
        isTrue,
      );
      if (role == UserRole.buyer) {
        expect(find.text('Home'), findsNothing);
        expect(find.text('body deliveries'), findsOneWidget);
      }
    });
  }

  for (final size in const [Size(360, 640), Size(390, 844)]) {
    final width = size.width.toInt();
    for (final role in UserRole.values) {
      testWidgets(
          '$width dp ${role.name}: the create button sits in the bar, over '
          'no tab and no content', (tester) async {
        useSize(tester, size);
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(buildApp(role));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Nothing floats: the button is the bar's last slot.
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(createButton, findsOneWidget);
        expect(
          find.descendant(of: find.byType(RoleNavBar), matching: createButton),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: createButton,
            matching: find.text(createWords[role]!),
          ),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(createNames[role]!), findsOneWidget);
        expect(find.byTooltip(createNames[role]!), findsOneWidget);

        final create = tester.getRect(createButton);
        final bar = tester.getRect(find.byType(RoleNavBar));
        expect(bar.bottom, size.height);
        expect(create.top, greaterThanOrEqualTo(bar.top));
        expect(create.bottom, lessThanOrEqualTo(bar.bottom));
        expect(create.right, lessThanOrEqualTo(bar.right));
        expect(create.height, greaterThanOrEqualTo(48));
        expect(create.width, greaterThanOrEqualTo(48));

        // The tab's page ends where the bar begins: the button covers
        // none of it.
        final tabs = tabsForRole(role);
        final page = tester.getRect(
          find.ancestor(
            of: find.text('body ${tabs.first.name}'),
            matching: find.byType(CreateButtonScrollBody),
          ),
        );
        expect(page.bottom, lessThanOrEqualTo(bar.top));
        expect(page.overlaps(create), isFalse);

        final rects = [
          for (final tab in tabs) tester.getRect(tabItem(tabLabels[tab]!)),
        ];
        for (var i = 0; i < tabs.length; i++) {
          expect(
            rects[i].overlaps(create),
            isFalse,
            reason: '${tabs[i].name} hit area overlaps the create button',
          );
          expect(rects[i].right, lessThanOrEqualTo(create.left + 0.01));
          expect(rects[i].width, moreOrLessEquals(rects.first.width));
          expect(rects[i].width, greaterThanOrEqualTo(48));
          expect(rects[i].height, greaterThanOrEqualTo(48));
        }

        // Every tab still takes its own tap: none lands on the button.
        for (final tab in tabs.reversed) {
          await tester.tap(find.text(tabLabels[tab]!));
          await tester.pumpAndSettle();
          expect(find.text('body ${tab.name}'), findsOneWidget);
        }
        semantics.dispose();
      });
    }
  }

  for (final locale in const [Locale('am'), Locale('om')]) {
    for (final role in UserRole.values) {
      testWidgets(
          '360 dp ${role.name} in ${locale.languageCode}: '
          'labels fit their tab', (tester) async {
        useSize(tester, const Size(360, 640));
        await tester.pumpWidget(buildApp(role, locale: locale));
        await tester.pumpAndSettle();

        final context = tester.element(find.byType(MainNavigation));
        final l10n = AppLocalizations.of(context)!;
        for (final tab in tabsForRole(role)) {
          final label = tab.label(l10n);
          final slot = tester.getRect(tabItem(label));
          final text = tester.getRect(find.text(label));
          expect(slot.left, lessThanOrEqualTo(text.left));
          expect(text.right, lessThanOrEqualTo(slot.right));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  // FUP-75: the shell shows the update banner over every role's tabs. The
  // flag is app-wide, so each test resets it after itself.
  group('update banner', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(SecurityEvents.instance.resetAppUpdateRequiredForTesting);

    for (final locale in const [Locale('en'), Locale('am'), Locale('om')]) {
      for (final role in UserRole.values) {
        testWidgets(
            '360 dp ${role.name} in ${locale.languageCode}: above every tab, '
            'tabs still work', (tester) async {
          useSize(tester, const Size(360, 640));
          SecurityEvents.instance.reportAppUpdateRequired();
          await tester.pumpWidget(buildApp(role, locale: locale));
          await tester.pumpAndSettle();

          final context = tester.element(find.byType(MainNavigation));
          final l10n = AppLocalizations.of(context)!;
          for (final tab in tabsForRole(role).reversed) {
            await tester.tap(tabItem(tab.label(l10n)));
            await tester.pumpAndSettle();
            final body = find.text('body ${tab.name}');
            expect(body, findsOneWidget);
            expect(find.text(l10n.appUpdateBannerMessage), findsOneWidget);
            expect(
              // What shows of it: long text scrolls inside.
              tester
                  .getRect(
                    find.ancestor(
                      of: find.byType(MaterialBanner),
                      matching: find.byType(SingleChildScrollView),
                    ),
                  )
                  .bottom,
              lessThanOrEqualTo(tester.getRect(body).top),
            );
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('after those, no banner: the reset left nothing behind',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    useSize(tester, const Size(360, 640));
    await tester.pumpWidget(buildApp(UserRole.buyer));
    await tester.pumpAndSettle();

    expect(SecurityEvents.instance.appUpdateRequired, isFalse);
    expect(find.byType(MaterialBanner), findsNothing);
  });

  // BUG-27: the floating create button covered the status chip of the
  // last card in view, and folded to its plus while the tab scrolled to
  // get out of the way. In the bar it covers nothing, so it keeps its
  // word and its place however the tab scrolls.
  group('the create button stays put while the tab scrolls', () {
    // The test font is twice as wide as the app's: on a large phone the
    // farmer's "Sell" has room beside the tabs, as it has on every phone
    // in the app's own font (word_fit_labels_test).
    const wide = Size(430, 932);

    // A screen reader and a long press get the full name.
    void expectNamed(String name) {
      expect(find.bySemanticsLabel(name), findsOneWidget);
      expect(find.byTooltip(name), findsOneWidget);
    }

    Future<void> scroll(WidgetTester tester, Finder target, double dy) async {
      await tester.drag(target, Offset(0, dy));
      await tester.pumpAndSettle();
    }

    for (final role in UserRole.values) {
      testWidgets(
          '${role.name}: same button going down, going up and on another '
          'tab, and the list is never rebuilt', (tester) async {
        useSize(tester, wide);
        final semantics = tester.ensureSemantics();
        final builds = ValueNotifier<int>(0);
        final landing = tabsForRole(role).first;
        await tester.pumpWidget(
          buildApp(
            role,
            tabBody: (tab) => tab != landing
                ? null
                : _CountedBody(
                    builds: builds,
                    child: ListView.builder(
                      key: const ValueKey('landing list'),
                      itemCount: 60,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 64, child: Text('row $i')),
                    ),
                  ),
          ),
        );
        await tester.pumpAndSettle();
        final name = createNames[role]!;
        final list = find.byKey(const ValueKey('landing list'));
        final settledBuilds = builds.value;
        final atRest = tester.getRect(createButton);
        final wordAtRest = createWordWidth(tester);
        final bar = tester.getRect(find.byType(RoleNavBar));
        if (role == UserRole.farmer) expect(wordAtRest, greaterThan(0));

        void expectUnchanged() {
          expect(tester.getRect(createButton), atRest);
          expect(createWordWidth(tester), wordAtRest);
          expect(tester.getRect(find.byType(RoleNavBar)), bar);
          expect(find.byType(FloatingActionButton), findsNothing);
          expectNamed(name);
        }

        expectUnchanged();
        await scroll(tester, list, -300);
        expectUnchanged();
        await scroll(tester, list, 100);
        expectUnchanged();
        await scroll(tester, list, -200);
        expectUnchanged();
        // The list scrolled under the bar, never under the button: its
        // last row in view ends at the bar.
        expect(tester.getRect(list).bottom, lessThanOrEqualTo(bar.top));
        expect(builds.value, settledBuilds);

        await tester.fling(list, const Offset(0, 2000), 3000);
        await tester.pumpAndSettle();
        expectUnchanged();

        // Another tab: the same button in the same place.
        await tester.tap(tabItem(tabLabels[tabsForRole(role)[1]]!));
        await tester.pumpAndSettle();
        expectUnchanged();
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    Order order(int i) => Order()
      ..orderId = 'order-$i'
      ..listingId = 'listing-$i'
      ..buyerId = 'buyer-00$i'
      ..farmerId = 'u-1'
      ..buyerName = 'Buyer $i'
      ..farmerName = 'Farmer'
      ..cropType = 'teff'
      ..quantity = 100
      ..pricePerUnit = 28
      ..totalPrice = 2800
      ..cropCost = 2800
      ..status = OrderStatus.created
      ..createdAt = DateTime.utc(2026, 11, 19)
      ..version = 1;

    for (final locale in const [Locale('en'), Locale('am'), Locale('om')]) {
      testWidgets(
          'farmer Orders in ${locale.languageCode}: the named button stays '
          'while the cards scroll, and covers none of them', (tester) async {
        useSize(tester, wide);
        final semantics = tester.ensureSemantics();
        final orderBloc = MockOrderBloc();
        when(() => orderBloc.state).thenReturn(
          OrdersLoaded(orders: [for (var i = 0; i < 12; i++) order(i)]),
        );
        when(() => orderBloc.stream).thenAnswer((_) => const Stream.empty());
        await tester.pumpWidget(
          BlocProvider<OrderBloc>.value(
            value: orderBloc,
            child: buildApp(
              UserRole.farmer,
              locale: locale,
              tabBody: (tab) =>
                  tab == RoleTab.orders ? const OrdersTabScreen() : null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = lookupAppLocalizations(locale);
        await tester.tap(tabItem(RoleTab.orders.label(l10n)));
        await tester.pumpAndSettle();
        final name = l10n.sellCrops;
        // The list's middle, under the header and the pills.
        final list = find.byType(RefreshIndicator);
        expect(find.byType(OrderCard), findsWidgets);
        final atRest = tester.getRect(createButton);
        final wordAtRest = createWordWidth(tester);
        final bar = tester.getRect(find.byType(RoleNavBar));

        void expectUnchanged() {
          expect(tester.getRect(createButton), atRest);
          expect(createWordWidth(tester), wordAtRest);
          expectNamed(name);
          // BUG-27: the page, and so every card and its status chip,
          // ends at the bar; the button is inside the bar.
          expect(
            tester.getRect(find.byType(OrdersTabScreen)).bottom,
            lessThanOrEqualTo(bar.top),
          );
          expect(atRest.top, greaterThanOrEqualTo(bar.top));
        }

        expectUnchanged();

        // The status pills scroll sideways: not the list.
        await tester.drag(
          find.byWidgetPredicate((w) => w is FwFilterPillRow),
          const Offset(-200, 0),
        );
        await tester.pumpAndSettle();
        expectUnchanged();

        await scroll(tester, list, -300);
        expectUnchanged();

        await scroll(tester, list, 120);
        expectUnchanged();
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    testWidgets(
        'farmer Home: the named button stays while the real Home scrolls',
        (tester) async {
      useSize(tester, wide);
      final semantics = tester.ensureSemantics();
      final buyerIntentBloc = MockBuyerIntentBloc();
      final cropListingBloc = MockCropListingBloc();
      final inboxBloc = MockInboxBloc();
      final tripListingBloc = MockTripListingBloc();
      final tripRepository = MockTripListingRepository();
      final syncExecutor = MockSyncExecutor();
      when(() => buyerIntentBloc.state).thenReturn(const BuyerIntentInitial());
      when(() => buyerIntentBloc.stream)
          .thenAnswer((_) => const Stream.empty());
      when(() => cropListingBloc.state)
          .thenReturn(const CropListingsLoaded(listings: []));
      when(() => cropListingBloc.stream)
          .thenAnswer((_) => const Stream.empty());
      when(() => inboxBloc.state).thenReturn(const InboxInitial());
      when(() => inboxBloc.stream).thenAnswer((_) => const Stream.empty());
      when(() => tripListingBloc.state).thenReturn(const TripListingInitial());
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => const Stream.empty());
      when(() => tripListingBloc.repository).thenReturn(tripRepository);
      when(() => syncExecutor.onSyncResult)
          .thenAnswer((_) => const Stream.empty());
      when(() => syncExecutor.isSyncing).thenReturn(false);

      await tester.pumpWidget(
        Provider<SyncExecutor>.value(
          value: syncExecutor,
          child: MultiBlocProvider(
            providers: [
              BlocProvider<BuyerIntentBloc>.value(value: buyerIntentBloc),
              BlocProvider<CropListingBloc>.value(value: cropListingBloc),
              BlocProvider<InboxBloc>.value(value: inboxBloc),
              BlocProvider<TripListingBloc>.value(value: tripListingBloc),
            ],
            child: buildApp(
              UserRole.farmer,
              tabBody: (tab) => tab == RoleTab.home
                  ? HomeScreen(onNavigateToTab: (_) {})
                  : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final name = createNames[UserRole.farmer]!;
      final home = find.byType(HomeScreen);
      final atRest = tester.getRect(createButton);
      final wordAtRest = createWordWidth(tester);
      final bar = tester.getRect(find.byType(RoleNavBar));
      expect(wordAtRest, greaterThan(0));

      void expectUnchanged() {
        expect(tester.getRect(createButton), atRest);
        expect(createWordWidth(tester), wordAtRest);
        expect(tester.getRect(home).bottom, lessThanOrEqualTo(bar.top));
        expectNamed(name);
      }

      expectUnchanged();
      await scroll(tester, home, -300);
      expectUnchanged();
      await scroll(tester, home, 120);
      expectUnchanged();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });

  // FUP-608: an admin role change reaches the app through a token refresh.
  // The old role's pushed screens close, the new role's first tab opens, and
  // every tab body mounts afresh, so nothing of the old role loads again.
  group('a role change of the signed-in session', () {
    late StreamController<AuthState> auth;
    late List<RoleTab> mounts;

    setUp(() {
      auth = StreamController<AuthState>.broadcast();
      mounts = [];
      when(() => authBloc.stream).thenAnswer((_) => auth.stream);
    });

    tearDown(() => auth.close());

    Future<void> emit(WidgetTester tester, AuthAuthenticated state) async {
      when(() => authBloc.state).thenReturn(state);
      auth.add(state);
      await tester.pumpAndSettle();
    }

    AuthAuthenticated session(UserRole role, {String idToken = 'i'}) =>
        AuthAuthenticated(
          userId: 'u-1',
          tokens: AuthTokens(
            accessToken: 'a',
            refreshToken: 'r',
            idToken: idToken,
          ),
          role: role,
        );

    Future<void> pumpShell(WidgetTester tester, UserRole role) async {
      useSize(tester, const Size(390, 844));
      await tester.pumpWidget(
        buildApp(
          role,
          tabBody: (tab) => _MountedBody(tab: tab, mounts: mounts),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pushScreen(WidgetTester tester) async {
      tester.state<NavigatorState>(find.byType(Navigator)).push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('old role screen')),
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('old role screen'), findsOneWidget);
    }

    List<String> barLabels(WidgetTester tester) => [
          for (final item
              in tester.widgetList<RoleNavItem>(find.byType(RoleNavItem)))
            item.label,
        ];

    for (final (from, to) in const [
      (UserRole.farmer, UserRole.trucker),
      (UserRole.farmer, UserRole.buyer),
      (UserRole.trucker, UserRole.farmer),
      (UserRole.trucker, UserRole.buyer),
      (UserRole.buyer, UserRole.farmer),
      (UserRole.buyer, UserRole.trucker),
    ]) {
      testWidgets(
          '${from.name} to ${to.name}: pushed screens close, the new '
          "role's first tab opens", (tester) async {
        await pumpShell(tester, from);
        final second = tabsForRole(from)[1];
        await tester.tap(tabItem(tabLabels[second]!));
        await tester.pumpAndSettle();
        expect(find.text('body ${second.name}'), findsOneWidget);
        await pushScreen(tester);

        await emit(tester, session(to));

        expect(find.text('old role screen'), findsNothing);
        expect(barLabels(tester), [
          for (final tab in tabsForRole(to)) tabLabels[tab],
        ]);
        expect(
          tester.widget<RoleNavItem>(find.byType(RoleNavItem).first).selected,
          isTrue,
        );
        expect(find.text('body ${tabsForRole(to).first.name}'), findsOneWidget);
        expect(mounts.last, tabsForRole(to).first);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
        'farmer to trucker on Home: the Home body mounts afresh for the '
        'new role', (tester) async {
      await pumpShell(tester, UserRole.farmer);
      expect(mounts, [RoleTab.home]);

      await emit(tester, session(UserRole.trucker));

      expect(mounts, [RoleTab.home, RoleTab.home]);
      expect(find.text('body home'), findsOneWidget);
    });

    testWidgets('a refresh with the same role changes nothing', (tester) async {
      await pumpShell(tester, UserRole.trucker);
      await tester.tap(tabItem('My Trips'));
      await tester.pumpAndSettle();
      await pushScreen(tester);
      final mounted = mounts.length;

      await emit(tester, session(UserRole.trucker, idToken: 'refreshed'));

      expect(find.text('old role screen'), findsOneWidget);
      // The shell under the pushed screen is offstage.
      final items = find.byType(RoleNavItem, skipOffstage: false);
      expect(tester.widget<RoleNavItem>(items.at(1)).selected, isTrue);
      expect(mounts, hasLength(mounted));
    });

    // A password step-up within the ID token's life after a change_role
    // gets a token of the new role. The shell closes the step-up dialog
    // while it waits for the bloc; the dialog must then not pop the shell.
    group('a step-up that brings another role', () {
      setUpAll(() => registerFallbackValue(_FakeAuthEvent()));

      for (final (from, to) in const [
        (UserRole.farmer, UserRole.trucker),
        (UserRole.farmer, UserRole.buyer),
        (UserRole.trucker, UserRole.farmer),
        (UserRole.trucker, UserRole.buyer),
        (UserRole.buyer, UserRole.farmer),
        (UserRole.buyer, UserRole.trucker),
      ]) {
        testWidgets('${from.name} to ${to.name}: the shell survives',
            (tester) async {
          AuthAuthenticated signedIn(UserRole role, AuthTokens tokens) =>
              AuthAuthenticated(
                userId: 'u-1',
                tokens: tokens,
                role: role,
                phoneNumber: '+251911234567',
              );
          const fresh =
              AuthTokens(accessToken: 'a2', refreshToken: 'r2', idToken: 'i2');
          bool? outcome;
          when(() => authBloc.add(any())).thenAnswer((invocation) {
            final event = invocation.positionalArguments.first;
            if (event is AuthStepUpSucceeded) {
              final next = signedIn(to, event.tokens);
              when(() => authBloc.state).thenReturn(next);
              scheduleMicrotask(() => auth.add(next));
            }
          });
          useSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            buildApp(
              from,
              tabBody: (tab) => tab != tabsForRole(from).first
                  ? null
                  : Builder(
                      builder: (context) => TextButton(
                        onPressed: () async => outcome = await showStepUpDialog(
                          context,
                          securityEvents: SecurityEvents.forTesting(),
                          authenticate: (_, __) async =>
                              AuthResult.success(fresh, userId: 'u-1'),
                        ),
                        child: const Text('pay'),
                      ),
                    ),
            ),
          );
          when(() => authBloc.state).thenReturn(signedIn(from, _tokens));
          await tester.pumpAndSettle();

          await tester.tap(find.text('pay'));
          // The focused password field's cursor blinks for ever.
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await tester.enterText(
            find.byKey(const Key('step_up_password_field')),
            'Secret123',
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('step_up_confirm_button')));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('step_up_password_field')), findsNothing);
          expect(find.byType(MainNavigation), findsOneWidget);
          expect(barLabels(tester), [
            for (final tab in tabsForRole(to)) tabLabels[tab],
          ]);
          // Closed by the shell, not confirmed: the old role's caller is gone.
          expect(outcome, isFalse);
        });
      }
    });

    // FUP-624: a sheet or dialog that closes itself after an await, closed
    // by the role change during it, must not pop the shell under it when
    // its answer comes during its closing animation.
    group('a sheet or dialog that closes itself after its await', () {
      for (final (from, to) in const [
        (UserRole.farmer, UserRole.trucker),
        (UserRole.farmer, UserRole.buyer),
        (UserRole.trucker, UserRole.farmer),
        (UserRole.trucker, UserRole.buyer),
        (UserRole.buyer, UserRole.farmer),
        (UserRole.buyer, UserRole.trucker),
      ]) {
        testWidgets('${from.name} to ${to.name}: the shell survives',
            (tester) async {
          final closing = SelfClosingAfterAwait(from);
          useSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            buildApp(
              from,
              tabBody: (tab) => tab == tabsForRole(from).first
                  ? closing.opener('open')
                  : null,
            ),
          );
          await tester.pumpAndSettle();
          await closing.openAndSend(tester, 'open');

          // The role change closes it; its answer comes while it animates.
          when(() => authBloc.state).thenReturn(session(to));
          auth.add(session(to));
          await tester.pump();
          expect(closing.shown, findsOneWidget);
          closing.answer();
          await tester.pump();
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(closing.shown, findsNothing);
          expect(find.byType(MainNavigation), findsOneWidget);
          expect(barLabels(tester), [
            for (final tab in tabsForRole(to)) tabLabels[tab],
          ]);
        });
      }
    });

    // FUP-687: a screen that closes itself, or puts another in its place,
    // from a bloc listener on its answer, closed by the role change while
    // the answer is under way, must neither pop the shell under it nor put
    // a screen of the old role in the shell's place.
    group('a screen that closes itself on its answer', () {
      for (final (from, to) in const [
        (UserRole.farmer, UserRole.trucker),
        (UserRole.farmer, UserRole.buyer),
        (UserRole.trucker, UserRole.farmer),
        (UserRole.trucker, UserRole.buyer),
        (UserRole.buyer, UserRole.farmer),
        (UserRole.buyer, UserRole.trucker),
      ]) {
        testWidgets('${from.name} to ${to.name}: the shell survives',
            (tester) async {
          final closing = SelfClosingOnAnswer(from);
          useSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            buildApp(
              from,
              tabBody: (tab) => tab == tabsForRole(from).first
                  ? closing.opener('open')
                  : null,
            ),
          );
          await tester.pumpAndSettle();
          await closing.open(tester, 'open');

          // The role change closes it; its answer comes while it animates.
          when(() => authBloc.state).thenReturn(session(to));
          auth.add(session(to));
          await tester.pump();
          expect(closing.shown, findsOneWidget);
          closing.answer();
          await tester.pump();
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(closing.shown, findsNothing);
          expect(closing.replacement, findsNothing);
          expect(find.byType(MainNavigation), findsOneWidget);
          expect(barLabels(tester), [
            for (final tab in tabsForRole(to)) tabLabels[tab],
          ]);
        });
      }
    });
  });
}

class _FakeAuthEvent extends Fake implements AuthEvent {}
