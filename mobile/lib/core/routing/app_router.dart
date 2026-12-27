import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/routing/route_names.dart';
import 'package:wereda_connect/core/utils/entity_id.dart';
import 'package:wereda_connect/features/account/presentation/widgets/finish_deletion_listener.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/screens/forgot_password_screen.dart';
import 'package:wereda_connect/features/auth/screens/login_screen.dart';
import 'package:wereda_connect/features/auth/screens/register_screen.dart';
import 'package:wereda_connect/features/auth/screens/reset_password_screen.dart';
import 'package:wereda_connect/features/auth/widgets/security_prompt_listener.dart';
import 'package:wereda_connect/features/buyer/presentation/screens/find_crops_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/browse_listings_screen.dart';
import 'package:wereda_connect/features/live_trip/presentation/share_consent_listener.dart';
import 'package:wereda_connect/features/messaging/presentation/screens/messages_inbox_screen.dart';
import 'package:wereda_connect/features/messaging/presentation/widgets/message_arrival_listener.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/screens/order_detail_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/browse_trips_screen.dart';
import 'package:wereda_connect/screens/deliveries_tab_screen.dart';
import 'package:wereda_connect/screens/home_screen.dart';
import 'package:wereda_connect/screens/orders_tab_screen.dart';
import 'package:wereda_connect/screens/payments_tab_screen.dart';
import 'package:wereda_connect/screens/profile_screen.dart';
import 'package:wereda_connect/screens/settings_screen.dart';
import 'package:wereda_connect/shared/layout/adaptive_shell.dart';
import 'package:wereda_connect/shared/navigation/role_navigation.dart';
import 'package:wereda_connect/shared/theme/signed_in_role.dart';
import 'package:wereda_connect/shared/widgets/app_update_banner.dart';

const _authRoutes = {
  '/login',
  '/register',
  '/forgot-password',
  '/reset-password',
};

/// Prefix of the order-detail route (`/orders/{orderId}`, ESC-21).
const orderDetailRoutePrefix = '/orders/';

/// Where the web router sends [location] for [authState], or null to stay.
///
/// Pure so it can be unit-tested without mounting the shell. Besides the
/// sign-in gate it applies the role guard (SIM-21): a wrong-role URL (typed,
/// bookmarked, stale) must not mount a screen whose loads the server would
/// refuse with 403, so it goes home instead. An order's own page is open to
/// every role: the server answers it only for the order's parties, and the
/// screen says so to anyone else.
String? webRedirect(AuthState authState, String location) {
  final isAuthRoute = _authRoutes.contains(location);
  if (authState is! AuthAuthenticated) {
    return isAuthRoute ? null : '/login';
  }
  final landing = landingRouteForRole(authState.role);
  if (isAuthRoute) return landing;
  // Only a plain id: an encoded slash or dot segment never reaches a path.
  if (location.startsWith(orderDetailRoutePrefix) &&
      isPlainEntityId(location.substring(orderDetailRoutePrefix.length))) {
    // WC-281: a Lite trucker has no part in any request.
    if (Environment.lite && authState.role == UserRole.trucker) return landing;
    return null;
  }
  // A role without a Home (the buyer) lands on its first tab, also from
  // `/`, where every sign-in and old bookmark arrives.
  if (!webRoutesForRole(authState.role).contains(location)) return landing;
  // Old bookmarks open the tab itself, so the bar marks it and offers its
  // create button.
  return _legacyTabRoutes[location];
}

/// The addresses the tabs had before, and the tab each now is.
const Map<String, String> _legacyTabRoutes = {
  '/marketplace': '/find-crops',
  '/listings': '/my-crops',
};

/// Creates the go_router configuration for web navigation.
///
/// On mobile, the existing AuthGate + MainNavigation pattern handles routing.
/// On web, go_router provides URL-based navigation with browser back/forward.
///
/// FUP-608: a new role for the same session (an admin role change) closes
/// the screens pushed over the pages and any dialog ([closeOverPages]). The
/// redirect then sends a page the new role may not open to its landing, and
/// a page it may open mounts afresh ([RoleScopedPage]).
GoRouter createWebRouter(AuthBloc authBloc) {
  final pushedRoutes = ShellPushedRoutesObserver();
  late final GoRouter router;
  final refresh = webRouterRefresh(authBloc, pushedRoutes, () => router);
  return router = GoRouter(
    refreshListenable: refresh,
    redirect: (context, state) =>
        webRedirect(authBloc.state, state.matchedLocation),
    routes: [
      // Auth routes (no shell)
      GoRoute(
        path: '/login',
        name: RouteNames.login,
        pageBuilder: _webPage((context, state) => const LoginScreen()),
      ),
      GoRoute(
        path: '/register',
        name: RouteNames.register,
        pageBuilder: _webPage((context, state) => const RegisterScreen()),
      ),
      GoRoute(
        path: '/forgot-password',
        name: RouteNames.forgotPassword,
        pageBuilder: _webPage(
          (context, state) => ForgotPasswordScreen(
            initialPhoneNumber: state.uri.queryParameters['phone'],
          ),
        ),
      ),
      GoRoute(
        path: '/reset-password',
        name: RouteNames.resetPassword,
        pageBuilder: _webPage(
          (context, state) => ResetPasswordScreen(
            phoneNumber: state.uri.queryParameters['phone'] ?? '',
          ),
        ),
      ),

      // Authenticated routes with adaptive shell. The arrival listener shows
      // an in-app banner when a chat message lands while the web app is open.
      ShellRoute(
        observers: [pushedRoutes],
        pageBuilder: (context, state, child) => webPageFor(
          state,
          MessageArrivalListener(
            child: SecurityPromptListener(
              // FUP-104: a write refused while the account's deletion is
              // unfinished offers "Finish deleting".
              child: FinishDeletionListener(
                // LT-09: a trucker's first pickup scan of a trip asks whether
                // to share where the truck is.
                child: ShareConsentListener(
                  child: AdaptiveShell(
                    pushedRoutes: pushedRoutes,
                    // FUP-75: "reload for the latest app" above every page
                    // while the server refuses this bundle's orders.
                    child: AppUpdateBanner(child: child),
                  ),
                ),
              ),
            ),
          ),
        ),
        routes: [
          GoRoute(
            path: '/',
            name: RouteNames.home,
            pageBuilder: _webPage((context, state) => const HomeScreen()),
          ),
          GoRoute(
            path: '/my-crops',
            name: RouteNames.myCrops,
            pageBuilder: _webPage(
              (context, state) =>
                  const BrowseListingsScreen(ownerMode: true, embedded: true),
            ),
          ),
          GoRoute(
            path: '/find-crops',
            name: RouteNames.findCrops,
            pageBuilder: _webPage(
              (context, state) => const FindCropsScreen(embedded: true),
            ),
          ),
          GoRoute(
            path: '/trips',
            name: RouteNames.trips,
            pageBuilder: _webPage(
              (context, state) => const BrowseTripsScreen(embedded: true),
            ),
          ),
          // Keep legacy routes for backward compatibility
          GoRoute(
            path: '/listings',
            name: RouteNames.listings,
            pageBuilder: _webPage(
              (context, state) =>
                  const BrowseListingsScreen(ownerMode: true, embedded: true),
            ),
          ),
          GoRoute(
            path: '/marketplace',
            name: RouteNames.marketplace,
            pageBuilder: _webPage(
              (context, state) => const FindCropsScreen(embedded: true),
            ),
          ),
          GoRoute(
            path: '/orders',
            name: RouteNames.orders,
            pageBuilder: _webPage((context, state) => const OrdersTabScreen()),
          ),
          // ESC-21: an order's own page (the bell, the Action-needed cards and
          // trip bookings open it on web), with a route-scoped OrderBloc like
          // the Orders tab's detail.
          GoRoute(
            path: '/orders/:orderId',
            name: RouteNames.orderDetail,
            pageBuilder: _webPage((context, state) {
              final orderId = state.pathParameters['orderId'] ?? '';
              return BlocProvider<OrderBloc>(
                create: (_) => OrderBloc(
                  repository: context.read<OrderBloc>().repository,
                ),
                child: OrderDetailScreen(orderId: orderId),
              );
            }),
          ),
          GoRoute(
            path: '/deliveries',
            name: RouteNames.deliveries,
            pageBuilder:
                _webPage((context, state) => const DeliveriesTabScreen()),
          ),
          GoRoute(
            path: '/payments',
            name: RouteNames.payments,
            pageBuilder:
                _webPage((context, state) => const PaymentsTabScreen()),
          ),
          GoRoute(
            path: '/messages',
            name: RouteNames.messages,
            pageBuilder:
                _webPage((context, state) => const MessagesInboxScreen()),
          ),
          GoRoute(
            path: '/profile',
            name: RouteNames.profile,
            pageBuilder: _webPage((context, state) => const ProfileScreen()),
          ),
          GoRoute(
            path: '/settings',
            name: RouteNames.settings,
            pageBuilder: _webPage((context, state) => const SettingsScreen()),
          ),
        ],
      ),
    ],
  );
}

/// The page every web route is shown in: Flutter's [MaterialPage], as
/// go_router 14 built it. go_router 18 builds its default pages from the
/// material_ui package and looks for material_ui's MaterialApp. This app's
/// `MaterialApp.router` comes from `package:flutter/material.dart`, so
/// go_router would otherwise fall back to pages with no transition.
@visibleForTesting
Page<void> webPageFor(GoRouterState state, Widget child) => MaterialPage<void>(
      key: state.pageKey,
      name: state.name ?? state.path,
      arguments: <String, String>{
        ...state.pathParameters,
        ...state.uri.queryParameters,
      },
      restorationId: state.pageKey.value,
      child: child,
    );

/// A [GoRoute.pageBuilder] that shows [builder]'s screen in [webPageFor],
/// mounted afresh for a new role ([RoleScopedPage]).
GoRouterPageBuilder _webPage(GoRouterWidgetBuilder builder) =>
    (context, state) => webPageFor(
          state,
          RoleScopedPage(
            location: state.matchedLocation,
            child: builder(context, state),
          ),
        );

/// The web router's refresh: GoRouter hears each auth state, and a role
/// change (FUP-608) closes what the shell navigator ([pushedRoutes]) and the
/// root navigator of [router] show over their pages ([closeOverPages]).
@visibleForTesting
WebAuthRefreshNotifier webRouterRefresh(
  AuthBloc authBloc,
  ShellPushedRoutesObserver pushedRoutes,
  GoRouter Function() router,
) =>
    WebAuthRefreshNotifier(
      authBloc,
      onRoleChanged: () => closeOverPages([
        pushedRoutes.navigator,
        router().routerDelegate.navigatorKey.currentState,
      ]),
    );

/// FUP-608: closes what each of [navigators] shows over its go_router pages
/// (screens pushed imperatively, dialogs, sheets). The pages stay.
@visibleForTesting
void closeOverPages(Iterable<NavigatorState?> navigators) {
  for (final navigator in navigators) {
    navigator?.popUntil((route) => route.settings is Page);
  }
}

/// FUP-608: the page at [location] mounts [child] afresh when the signed-in
/// role changes from one role to another (an admin role change) and the new
/// role may still open it, so no state or load of the old role's screen
/// lives on. A page the new role may not open is left as it is: the
/// redirect is taking it away, and mounting it again would load it for the
/// wrong role. A sign-in or a sign-out (no role on one side) keeps it too: a
/// screen mounted again with no session would load for nobody.
@visibleForTesting
class RoleScopedPage extends StatefulWidget {
  const RoleScopedPage({
    required this.location,
    required this.child,
    super.key,
  });

  final String location;
  final Widget child;

  @override
  State<RoleScopedPage> createState() => _RoleScopedPageState();
}

class _RoleScopedPageState extends State<RoleScopedPage> {
  UserRole? _role;
  int _mount = 0;

  @override
  Widget build(BuildContext context) {
    final role = watchSignedInRole(context);
    if (role != null) {
      if (_role != null &&
          role != _role &&
          webRedirect(context.read<AuthBloc>().state, widget.location) ==
              null) {
        _mount++;
      }
      _role = role;
    }
    return KeyedSubtree(key: ValueKey(_mount), child: widget.child);
  }
}

/// Notifies GoRouter when auth state changes, and calls [onRoleChanged]
/// when the signed-in session takes another role ([isRoleChangeOf]; an
/// [AuthLoading] in between does not count as a state).
@visibleForTesting
class WebAuthRefreshNotifier extends ChangeNotifier {
  WebAuthRefreshNotifier(AuthBloc authBloc, {this.onRoleChanged})
      : _settled = authBloc.state {
    _subscription = authBloc.stream.listen((state) {
      notifyListeners();
      if (state is AuthLoading) return;
      final previous = _settled;
      _settled = state;
      if (isRoleChangeOf(previous, state)) onRoleChanged?.call();
    });
  }

  late final StreamSubscription<AuthState> _subscription;

  /// The last auth state that was not [AuthLoading].
  AuthState _settled;

  final VoidCallback? onRoleChanged;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
