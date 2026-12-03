import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/bloc/conflict_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/screens/messages_inbox_screen.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/bloc/conflict_state.dart';
import 'package:wereda_connect/features/conflict_resolution/presentation/screens/conflict_resolution_screen.dart';
import 'package:wereda_connect/features/buyer/presentation/screens/create_intent_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/browse_listings_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/create_crop_listing_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/browse_trips_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/create_trip_screen.dart';
import 'package:wereda_connect/screens/deliveries_tab_screen.dart';
import 'package:wereda_connect/screens/home_screen.dart';
import 'package:wereda_connect/screens/market_screen.dart';
import 'package:wereda_connect/screens/orders_tab_screen.dart';
import 'package:wereda_connect/screens/payments_tab_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/navigation/role_nav_bar.dart';
import 'package:wereda_connect/shared/navigation/role_navigation.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/app_update_banner.dart';

/// Main navigation: a role-shaped bar of three tabs and the role's create
/// button.
///
/// Tab sets come from [tabsForRole] — each role's bar reflects its actual
/// job (see role_navigation.dart). The bar's button is the role's create
/// verb.
/// No AppBar — each screen manages its own header.
/// Profile accessible from header icon on each screen.
///
/// FUP-608: when the signed-in session takes another role (an admin role
/// change), the screens pushed over the shell (and any dialog) close, the
/// new role's first tab opens and every tab body mounts afresh, so no state
/// or load of the old role's screens lives on.
class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key, this.tabBodyBuilder});

  /// Replaces the real tab screens, so a test can lay out the bar and FAB
  /// without every screen's blocs and repositories.
  @visibleForTesting
  final Widget Function(RoleTab tab)? tabBodyBuilder;

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;
  bool _isOnline = true;
  int _homeRefreshKey = 0;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// The signed-in session the tabs were last built for (FUP-608).
  AuthAuthenticated? _session;

  /// Moves on each role change: the tab bodies mount afresh.
  int _roleMount = 0;

  @override
  void initState() {
    super.initState();
    final monitor = context.read<ConnectivityMonitor>();
    monitor.isConnected().then((online) {
      if (mounted) setState(() => _isOnline = online);
    });
    _connectivitySub = monitor.onConnectivityChanged.listen((results) {
      final online = monitor.isConnectedFromResults(results);
      if (mounted) setState(() => _isOnline = online);
    });
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  void _refreshHome() {
    if (mounted) setState(() => _homeRefreshKey++);
  }

  List<Widget> _buildScreens(UserRole role) {
    final tabBodyBuilder = widget.tabBodyBuilder;
    if (tabBodyBuilder != null) {
      return [for (final tab in tabsForRole(role)) tabBodyBuilder(tab)];
    }
    return [
      for (final tab in tabsForRole(role))
        switch (tab) {
          RoleTab.home => HomeScreen(
              key: ValueKey('home_$_homeRefreshKey'),
              isOnline: _isOnline,
              onNavigateToTab: (index) {
                setState(() => _currentIndex = index);
              },
            ),
          RoleTab.myCrops => BrowseListingsScreen(
              ownerMode: true,
              embedded: true,
              // The empty state's "Back to Home".
              onBackToHome: () => setState(() => _currentIndex = 0),
            ),
          RoleTab.myTrips => const BrowseTripsScreen(embedded: true),
          RoleTab.market => const MarketScreen(),
          RoleTab.orders => const OrdersTabScreen(),
          RoleTab.deliveries => DeliveriesTabScreen(
              // The empty state's buttons ("Find crops", "See my orders")
              // switch tabs.
              onNavigateToTab: (index) {
                setState(() => _currentIndex = index);
              },
            ),
          RoleTab.payments => const PaymentsTabScreen(),
          // Never a bar tab (sidebar-extra only); reachable from the home
          // header on mobile. Handled here to keep the switch exhaustive.
          RoleTab.messages => const MessagesInboxScreen(),
          RoleTab.findTrips => const BrowseTripsScreen(),
        },
    ];
  }

  Future<void> _onFabPressed(BuildContext context, UserRole role) async {
    switch (role) {
      case UserRole.farmer:
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const CreateCropListingScreen(),
          ),
        );
      case UserRole.trucker:
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const CreateTripScreen(),
          ),
        );
      case UserRole.buyer:
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const CreateIntentScreen(),
          ),
        );
    }
    _refreshHome();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final shell = BlocBuilder<AuthBloc, AuthState>(
      buildWhen: (prev, curr) =>
          prev is! AuthAuthenticated ||
          curr is! AuthAuthenticated ||
          prev.role != curr.role,
      builder: (context, authState) {
        final role =
            authState is AuthAuthenticated ? authState.role : UserRole.farmer;
        if (authState is AuthAuthenticated) {
          if (isRoleChangeOf(_session, authState)) {
            _currentIndex = 0;
            _roleMount++;
          }
          _session = authState;
        }
        final screens = _buildScreens(role);
        final tabs = tabsForRole(role);
        // Role changes rebuild the tab set; never index past it.
        if (_currentIndex >= screens.length) _currentIndex = 0;

        return BlocListener<ConflictBloc, ConflictState>(
          listener: (context, state) {
            if (state is ConflictPending) {
              final messenger = ScaffoldMessenger.of(context);
              final message = l10n.conflictBannerSingle(
                conflictEntityLabel(l10n, state.conflict.entityType),
              );
              messenger.showMaterialBanner(
                MaterialBanner(
                  backgroundColor: AppTheme.statusWarning.withAlpha(25),
                  leading: const Icon(
                    Icons.sync,
                    size: 24,
                    color: AppTheme.statusWarning,
                  ),
                  content: Text(
                    message,
                    style: Theme.of(context).textTheme.bodyLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [
                    TextButton(
                      onPressed: () {
                        messenger.hideCurrentMaterialBanner();
                        // ConflictResolutionScreen is Scaffold-less bottom-sheet
                        // content; present it as a modal bottom sheet so it has a
                        // surface + backdrop instead of rendering on a bare black
                        // full-screen route.
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => BlocProvider.value(
                            value: context.read<ConflictBloc>(),
                            child: ConflictResolutionScreen(
                              conflict: state.conflict,
                            ),
                          ),
                        );
                      },
                      child: Text(l10n.conflictBannerAction),
                    ),
                  ],
                  onVisible: () {
                    Future.delayed(const Duration(seconds: 8), () {
                      messenger.hideCurrentMaterialBanner();
                    });
                  },
                ),
              );
            }
          },
          // BUG-27: the create button folds to its plus while the tab
          // scrolls toward its end. Another tab opens at its top, with the
          // label.
          child: CreateButtonScrollScope(
            resetKey: _currentIndex,
            child: Scaffold(
              // FUP-75: "update the app" over every tab while the server
              // refuses this build's orders.
              body: AppUpdateBanner(
                child: CreateButtonScrollBody(
                  child: KeyedSubtree(
                    key: ValueKey(_roleMount),
                    child: screens[_currentIndex],
                  ),
                ),
              ),
              // The role's one create verb ends the bar, labeled: an
              // icon-only "+" assumes app-convention literacy; a verb
              // assumes nothing.
              bottomNavigationBar: RoleNavBar(
                role: role,
                tabs: tabs,
                currentIndex: _currentIndex,
                onSelected: (i) => setState(() => _currentIndex = i),
                onCreate: () => _onFabPressed(context, role),
              ),
            ),
          ),
        );
      },
    );

    return BlocListener<AuthBloc, AuthState>(
      listenWhen: isRoleChangeOf,
      listener: (context, _) =>
          Navigator.of(context).popUntil((route) => route.isFirst),
      child: shell,
    );
  }
}
