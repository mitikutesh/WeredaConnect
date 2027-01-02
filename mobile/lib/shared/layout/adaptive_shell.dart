import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/buyer/presentation/screens/create_intent_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/create_crop_listing_screen.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/create_trip_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/layout/breakpoints.dart';
import 'package:wereda_connect/shared/navigation/role_nav_bar.dart';
import 'package:wereda_connect/shared/navigation/role_navigation.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';

/// Adaptive shell that switches between sidebar, rail, and bottom navigation.
///
/// - Desktop (>1024px): Full sidebar (260px) with labels, the role's create
///   button and the user card (Web · Buyer deliveries board)
/// - Tablet (600–1024px): Collapsed rail (72px) with icons; the create
///   button floats over the content as on the phone
/// - Mobile (<600px): the same [RoleNavBar] and floating [RoleCreateButton]
///   the device shell draws, so the browser matches the phone boards
///
/// Navigation is **role-shaped** and comes from [tabsForRole] — the same
/// single source of truth the mobile shell uses, so both platforms always
/// present identical destination sets per role. The sidebar
/// (tablet/desktop) appends [sidebarExtrasForRole] so destinations that
/// didn't earn a bar slot stay one click away on wide screens.
///
/// The role FAB shows only on a tab root: it hides on non-tab routes
/// (profile, settings) and while [pushedRoutes] reports a screen pushed on
/// top of the shell's navigator, so it never covers that screen's own
/// actions (SIM-44). Floating, it folds to its plus while the tab page
/// scrolls toward its end, as on the device (BUG-27).
class AdaptiveShell extends StatelessWidget {
  final Widget child;

  /// Tracks screens pushed imperatively onto the shell navigator. Null (tests,
  /// standalone use) means none are ever reported.
  final ShellPushedRoutesObserver? pushedRoutes;

  const AdaptiveShell({required this.child, this.pushedRoutes, super.key});

  static final ValueNotifier<int> _noPushedRoutes = ValueNotifier<int>(0);

  // ── Destination helpers ──────────────────────────────────────────────

  List<_NavDestination> _destinations(
    AppLocalizations l10n,
    UserRole role, {
    required bool includeSidebarExtras,
  }) {
    final tabs = [
      ...tabsForRole(role),
      if (includeSidebarExtras) ...sidebarExtrasForRole(role),
    ];
    return [
      for (final tab in tabs)
        _NavDestination(
          tab,
          tab.icon,
          tab.activeIcon,
          tab.label(l10n),
          tab.route,
        ),
    ];
  }

  int _currentIndex(BuildContext context, List<_NavDestination> dests) {
    final location = GoRouterState.of(context).matchedLocation;
    for (int i = 0; i < dests.length; i++) {
      final route = dests[i].route;
      if (route == '/') {
        if (location == '/' || location.isEmpty) return i;
      } else if (location.startsWith(route)) {
        return i;
      }
    }
    // Routes like /settings and /profile are not in the nav destinations.
    // Return -1 so no nav item is highlighted.
    return -1;
  }

  /// Whether the location is a tab's own page, not a page under it: the
  /// bar highlights Orders on `/orders/{id}`, but that is a detail screen
  /// (no create button, no bar, as on the boards).
  bool _onTabRoot(BuildContext context, List<_NavDestination> dests) {
    final location = GoRouterState.of(context).matchedLocation;
    final path = location.isEmpty ? '/' : location;
    return dests.any((d) => d.route == path);
  }

  void _onDestinationSelected(
    BuildContext context,
    int index,
    List<_NavDestination> dests,
  ) {
    if (index >= 0 && index < dests.length) {
      context.go(dests[index].route);
    }
  }

  // ── FAB ──────────────────────────────────────────────────────────────

  Future<void> _onFabPressed(BuildContext context, UserRole role) async {
    Widget screen;
    switch (role) {
      case UserRole.farmer:
        screen = const CreateCropListingScreen();
      case UserRole.trucker:
        screen = const CreateTripScreen();
      case UserRole.buyer:
        screen = const CreateIntentScreen();
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    // Re-navigate to current route to force child rebuild (refreshes overview stats)
    if (context.mounted) {
      final location = GoRouterState.of(context).matchedLocation;
      // ignore: use_build_context_synchronously
      context.go(location);
    }
  }

  Widget _fab(
    BuildContext context,
    UserRole role, {
    required bool onTabRoot,
    bool expanded = false,
    bool floating = false,
  }) {
    return ValueListenableBuilder<int>(
      valueListenable: pushedRoutes?.count ?? _noPushedRoutes,
      builder: (context, pushed, _) {
        if (!onTabRoot || pushed > 0) return const SizedBox.shrink();
        return RoleCreateButton(
          role: role,
          expanded: expanded,
          floating: floating,
          onPressed: () => _onFabPressed(context, role),
        );
      },
    );
  }

  // ── Build ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final windowClass = Breakpoints.of(context);
    final l10n = AppLocalizations.of(context)!;

    final authState = context.watch<AuthBloc>().state;
    final role =
        authState is AuthAuthenticated ? authState.role : UserRole.farmer;

    if (windowClass == WindowClass.mobile) {
      final dests = _destinations(l10n, role, includeSidebarExtras: false);
      final selectedIndex = _currentIndex(context, dests);
      final onTabRoot = _onTabRoot(context, dests);
      // A detail page under a tab (`/orders/{id}`) and a pushed screen are
      // full pages on the boards: no bar under them, no create button over
      // their own pinned actions.
      final detailRoute = selectedIndex >= 0 && !onTabRoot;

      return CreateButtonScrollScope(
        resetKey: selectedIndex,
        child: ValueListenableBuilder<int>(
          valueListenable: pushedRoutes?.count ?? _noPushedRoutes,
          builder: (context, pushed, _) {
            final fullPage = detailRoute || pushed > 0;
            return Scaffold(
              body: CreateButtonScrollBody(
                enabled: onTabRoot && pushed == 0,
                child: child,
              ),
              bottomNavigationBar: fullPage
                  ? null
                  : RoleNavBar(
                      role: role,
                      tabs: [for (final d in dests) d.tab],
                      // Profile and settings sit outside the bar: nothing
                      // selected.
                      currentIndex: selectedIndex < 0 ? null : selectedIndex,
                      onSelected: (i) =>
                          _onDestinationSelected(context, i, dests),
                      // The create verb belongs to a tab's own page.
                      onCreate:
                          onTabRoot ? () => _onFabPressed(context, role) : null,
                    ),
            );
          },
        ),
      );
    }

    // Tablet / Desktop: sidebar with the bar's tabs plus the extras
    final isDesktop = windowClass == WindowClass.desktop;
    final dests = _destinations(l10n, role, includeSidebarExtras: true);
    final selectedIndex = _currentIndex(context, dests);
    final onTabRoot = _onTabRoot(context, dests);

    return CreateButtonScrollScope(
      resetKey: selectedIndex,
      child: Scaffold(
        backgroundColor: AppTheme.ground,
        // The rail has no room for the labelled button: it floats over the
        // content as on the phone.
        floatingActionButton: isDesktop
            ? null
            : _fab(context, role, onTabRoot: onTabRoot, floating: true),
        // Centred over the page, not over the page plus the rail.
        floatingActionButtonLocation: const _CenterOfPageFloat(
          Breakpoints.sidebarCollapsed,
        ),
        body: _SidebarThenPage(
          sidebar: _Sidebar(
            expanded: isDesktop,
            selectedIndex: selectedIndex,
            destinations: dests,
            accent: context.roleColors.dark,
            currentLocation: GoRouterState.of(context).matchedLocation,
            onSelected: (i) => _onDestinationSelected(context, i, dests),
            onProfileTap: () => context.go('/profile'),
            onSettingsTap: () => context.go('/settings'),
            actionButton: isDesktop
                ? _fab(context, role, onTabRoot: onTabRoot, expanded: true)
                : null,
            role: role,
          ),
          // Content: the sidebar lists the account pages, so headers leave
          // out their account button. Only the page folds the floating
          // button, not the rail beside it.
          page: SidebarScope(
            child: ValueListenableBuilder<int>(
              valueListenable: pushedRoutes?.count ?? _noPushedRoutes,
              child: child,
              builder: (context, pushed, page) => CreateButtonScrollBody(
                enabled: onTabRoot && pushed == 0,
                child: page!,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Counts pageless routes (screens opened with `Navigator.push`) sitting on
/// top of the shell navigator's go_router pages. Attach it to the
/// `ShellRoute` via `observers` and pass it to [AdaptiveShell].
///
/// go_router's own pages carry a [Page] as their settings and are ignored, so
/// tab switches never skew the count; pushed routes that go_router drops on a
/// tab switch arrive through [didRemove].
class ShellPushedRoutesObserver extends NavigatorObserver {
  final ValueNotifier<int> count = ValueNotifier<int>(0);

  bool _isPushedScreen(Route<dynamic>? route) =>
      route is PageRoute && route.settings is! Page;

  int _depth = 0;

  void _adjust(Route<dynamic>? route, int delta) {
    if (!_isPushedScreen(route)) return;
    _depth = (_depth + delta).clamp(0, 1 << 20);
    // go_router drops pages during build; notifying the shell then would
    // mark an ancestor dirty mid-build, so publish after the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        count.value = _depth;
      });
    } else {
      count.value = _depth;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _adjust(route, 1);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _adjust(route, -1);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _adjust(route, -1);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _adjust(oldRoute, -1);
    _adjust(newRoute, 1);
  }
}

// ═══════════════════════════════════════════════════════════════════════
// Private widgets
// ═══════════════════════════════════════════════════════════════════════

/// [FloatingActionButtonLocation.centerFloat], moved half the rail's width
/// toward the page so the button is centred over the content.
class _CenterOfPageFloat extends FloatingActionButtonLocation {
  final double railWidth;

  const _CenterOfPageFloat(this.railWidth);

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final centre =
        FloatingActionButtonLocation.centerFloat.getOffset(scaffoldGeometry);
    final shift = railWidth / 2;
    return switch (scaffoldGeometry.textDirection) {
      TextDirection.ltr => centre.translate(shift, 0),
      TextDirection.rtl => centre.translate(-shift, 0),
    };
  }
}

/// The sidebar beside the page, in that order for a screen reader and for
/// Tab (A-7).
///
/// The tab's navigator puts a modal barrier under its page, and a barrier
/// hides from screen readers everything painted before it in its semantics
/// container: without a container of its own, the page hid the whole
/// sidebar. The navigator also focuses the page's scope on every push, so
/// the first Tab would stay in the page: while nothing is focused, Tab
/// starts at the sidebar instead.
class _SidebarThenPage extends StatefulWidget {
  final Widget sidebar;
  final Widget page;

  const _SidebarThenPage({required this.sidebar, required this.page});

  @override
  State<_SidebarThenPage> createState() => _SidebarThenPageState();
}

class _SidebarThenPageState extends State<_SidebarThenPage> {
  final FocusNode _sidebar = FocusNode(
    debugLabel: 'sidebar',
    skipTraversal: true,
    canRequestFocus: false,
  );

  late final Map<Type, Action<Intent>> _actions = {
    NextFocusIntent: _StartAtSidebarAction(_sidebar),
  };

  @override
  void dispose() {
    _sidebar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: _actions,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Row(
          children: [
            FocusTraversalOrder(
              order: const NumericFocusOrder(0),
              child: FocusTraversalGroup(
                child: Focus(
                  focusNode: _sidebar,
                  child: Semantics(
                    container: true,
                    sortKey: const OrdinalSortKey(0),
                    child: widget.sidebar,
                  ),
                ),
              ),
            ),
            Expanded(
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: FocusTraversalGroup(
                  child: Semantics(
                    container: true,
                    sortKey: const OrdinalSortKey(1),
                    child: widget.page,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tab with no item focused on a page (only the page's scope) moves to the
/// sidebar's first item; any other Tab moves on as usual. A sheet or dialog
/// on the tab's navigator is not a page: Tab stays in it.
class _StartAtSidebarAction extends NextFocusAction {
  final FocusNode sidebar;

  _StartAtSidebarAction(this.sidebar);

  @override
  bool invoke(NextFocusIntent intent) {
    final scope = primaryFocus;
    final scopeContext = scope?.context;
    if (scope is FocusScopeNode &&
        scopeContext != null &&
        ModalRoute.of(scopeContext) is PageRoute) {
      final first = ReadingOrderTraversalPolicy()
          .sortDescendants(sidebar.traversalDescendants, sidebar)
          .firstOrNull;
      if (first != null) {
        first.requestFocus();
        return true;
      }
    }
    return super.invoke(intent);
  }
}

/// Full sidebar (desktop) or compact rail (tablet).
class _Sidebar extends StatelessWidget {
  final bool expanded;
  final int selectedIndex;
  final List<_NavDestination> destinations;
  final Color accent;
  final String currentLocation;
  final ValueChanged<int> onSelected;
  final VoidCallback onProfileTap;
  final VoidCallback onSettingsTap;
  final Widget? actionButton;
  final UserRole role;

  const _Sidebar({
    required this.expanded,
    required this.selectedIndex,
    required this.destinations,
    required this.accent,
    required this.currentLocation,
    required this.onSelected,
    required this.onProfileTap,
    required this.onSettingsTap,
    required this.role,
    this.actionButton,
  });

  @override
  Widget build(BuildContext context) {
    final width =
        expanded ? Breakpoints.sidebarExpanded : Breakpoints.sidebarCollapsed;

    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          right: BorderSide(
            color: AppTheme.line,
          ),
        ),
      ),
      child: Column(
        children: [
          // App branding
          _SidebarHeader(expanded: expanded),
          const SizedBox(height: 20),
          // Navigation items
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 20 : 12),
              children: [
                for (int i = 0; i < destinations.length; i++)
                  _SidebarItem(
                    item: destinations[i],
                    selected: selectedIndex == i,
                    expanded: expanded,
                    accent: accent,
                    onTap: () => onSelected(i),
                  ),
                if (expanded && actionButton != null) ...[
                  const SizedBox(height: 24),
                  actionButton!,
                ],
              ],
            ),
          ),
          // Bottom section: settings, then the user card (the board has no
          // rule above it).
          _SidebarFooter(
            expanded: expanded,
            role: role,
            isSettingsActive: currentLocation.startsWith('/settings'),
            isProfileActive: currentLocation.startsWith('/profile'),
            onProfileTap: onProfileTap,
            onSettingsTap: onSettingsTap,
          ),
        ],
      ),
    );
  }
}

class _SidebarHeader extends StatelessWidget {
  final bool expanded;

  const _SidebarHeader({required this.expanded});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        expanded ? 20 : 12,
        MediaQuery.of(context).padding.top + 28,
        expanded ? 20 : 12,
        8,
      ),
      child: Row(
        mainAxisAlignment:
            expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          // The Web board's mark: 40 px, the role's colour, the tractor.
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: context.roleColors.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.agriculture,
              color: Colors.white,
              size: 25,
            ),
          ),
          if (expanded) ...[
            const SizedBox(width: 10),
            Expanded(
              // The board's 18 px name; it shrinks before it is cut where
              // the sidebar or large text leaves less room.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  Environment.lite
                      ? AppLocalizations.of(context)!.appNameLite
                      : AppLocalizations.of(context)!.appName,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.36,
                  ),
                  maxLines: 1,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A sidebar entry a keyboard and a screen reader can reach (A-7): it takes
/// focus in Tab order, Enter or Space opens it, and a 2 px ring in
/// [focusColor] shows keyboard focus. [builder] draws the entry, told
/// whether the mouse is over it.
class _SidebarButton extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final BorderRadius borderRadius;
  final Color focusColor;
  final Widget Function(BuildContext context, bool hovered) builder;

  const _SidebarButton({
    required this.label,
    required this.onTap,
    required this.borderRadius,
    required this.focusColor,
    required this.builder,
    this.selected = false,
  });

  @override
  State<_SidebarButton> createState() => _SidebarButtonState();
}

class _SidebarButtonState extends State<_SidebarButton> {
  bool _hovered = false;
  bool _focused = false;

  // Enter is a ButtonActivateIntent on the web, Space an ActivateIntent.
  late final Map<Type, Action<Intent>> _actions = {
    ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: _activate),
    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
      onInvoke: _activate,
    ),
  };

  Object? _activate(Intent _) {
    widget.onTap();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      actions: _actions,
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (value) => setState(() => _hovered = value),
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.label,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              border: _focused
                  ? Border.all(color: widget.focusColor, width: 2)
                  : null,
            ),
            child: widget.builder(context, _hovered),
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final _NavDestination item;
  final bool selected;
  final bool expanded;
  final Color accent;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.item,
    required this.selected,
    required this.expanded,
    required this.accent,
    required this.onTap,
  });

  Widget _icon(Color color, double size) {
    final icon = Icon(
      selected ? item.selectedIcon : item.icon,
      color: color,
      size: size,
    );
    if (item.tab != RoleTab.messages) return icon;
    return BlocBuilder<InboxBloc, InboxState>(
      builder: (context, state) {
        final unread = state is InboxLoaded ? state.totalUnread : 0;
        if (unread <= 0) return icon;
        return Badge(
          label: Text('$unread'),
          backgroundColor: AppTheme.statusWarning,
          textColor: Colors.white,
          child: icon,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // The role's dark shade on the board's warm ground: the plain role
    // colour falls under 4.5:1 there for the farmer and the buyer.
    final iconColor = selected ? accent : AppTheme.inkSoft;
    final textColor = selected ? accent : AppTheme.inkSoft;
    final borderRadius = BorderRadius.circular(12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _SidebarButton(
        label: item.label,
        selected: selected,
        onTap: onTap,
        borderRadius: borderRadius,
        focusColor: accent,
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 44,
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? 12 : 0,
          ),
          decoration: BoxDecoration(
            color: selected
                ? AppTheme.sidebarSelected
                : hovered
                    ? AppTheme.paper
                    : Colors.transparent,
            borderRadius: borderRadius,
          ),
          child: expanded
              ? Row(
                  children: [
                    _icon(iconColor, 20),
                    const SizedBox(width: 12),
                    // A long Amharic or Afaan Oromoo label ends in an
                    // ellipsis instead of pushing out of the sidebar.
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                )
              : Center(
                  child: Tooltip(
                    message: item.label,
                    child: _icon(iconColor, 22),
                  ),
                ),
        ),
      ),
    );
  }
}

class _SidebarFooter extends StatelessWidget {
  final bool expanded;
  final UserRole role;
  final bool isSettingsActive;
  final bool isProfileActive;
  final VoidCallback onProfileTap;
  final VoidCallback onSettingsTap;

  const _SidebarFooter({
    required this.expanded,
    required this.onProfileTap,
    required this.onSettingsTap,
    required this.role,
    this.isSettingsActive = false,
    this.isProfileActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final name = authState is AuthAuthenticated ? authState.userName : '';
    final woreda =
        authState is AuthAuthenticated ? (authState.woreda ?? '') : '';
    final initials = name.isNotEmpty
        ? (name.length > 1
            ? name.substring(0, 2).toUpperCase()
            : name[0].toUpperCase())
        : 'WC';
    final l10n = AppLocalizations.of(context)!;
    final roleName = switch (role) {
      UserRole.farmer => l10n.farmer,
      UserRole.trucker => l10n.trucker,
      UserRole.buyer => l10n.buyer,
    };
    // What the user does and where, as on the Web board: "Buyer · Merkato".
    // The role comes first so a long place name is what gets cut.
    final subtitle = woreda.isNotEmpty ? '$roleName · $woreda' : roleName;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        expanded ? 20 : 12,
        12,
        expanded ? 20 : 12,
        20,
      ),
      child: Column(
        children: [
          // Settings Row
          _SidebarFooterButton(
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            label: AppLocalizations.of(context)!.settings,
            expanded: expanded,
            isActive: isSettingsActive,
            onTap: onSettingsTap,
          ),
          const SizedBox(height: 8),
          // User profile tile
          _SidebarButton(
            label: name.isEmpty ? AppLocalizations.of(context)!.profile : name,
            selected: isProfileActive,
            onTap: onProfileTap,
            borderRadius: BorderRadius.circular(12),
            focusColor: context.roleColors.dark,
            builder: (context, _) => Container(
              padding: EdgeInsets.symmetric(
                horizontal: expanded ? 8 : 0,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: isProfileActive
                    ? AppTheme.sidebarSelected
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: expanded
                  ? Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.segmentTrack,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials,
                            style: const TextStyle(
                              color: AppTheme.slate,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.isNotEmpty ? name : roleName,
                                style: const TextStyle(
                                  color: AppTheme.ink,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  color: AppTheme.slate,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: Tooltip(
                        message: name,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.segmentTrack,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials,
                            style: const TextStyle(
                              color: AppTheme.slate,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarFooterButton extends StatelessWidget {
  final IconData icon;
  final IconData? selectedIcon;
  final String label;
  final bool expanded;
  final bool isActive;
  final VoidCallback onTap;

  const _SidebarFooterButton({
    required this.icon,
    required this.label,
    required this.expanded,
    required this.onTap,
    this.selectedIcon,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? context.roleColors.dark : AppTheme.inkSoft;
    final displayIcon = isActive ? (selectedIcon ?? icon) : icon;
    final borderRadius = BorderRadius.circular(12);

    return _SidebarButton(
      label: label,
      selected: isActive,
      onTap: onTap,
      borderRadius: borderRadius,
      focusColor: context.roleColors.dark,
      builder: (context, hovered) => Container(
        height: 44,
        padding: EdgeInsets.symmetric(
          horizontal: expanded ? 12 : 0,
        ),
        decoration: BoxDecoration(
          color: isActive
              ? AppTheme.sidebarSelected
              : hovered
                  ? AppTheme.paper
                  : Colors.transparent,
          borderRadius: borderRadius,
        ),
        child: expanded
            ? Row(
                children: [
                  Icon(displayIcon, color: color, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            : Center(
                child: Tooltip(
                  message: label,
                  child: Icon(displayIcon, color: color, size: 22),
                ),
              ),
      ),
    );
  }
}

/// Navigation destination with route info for role-aware navigation.
class _NavDestination {
  final RoleTab tab;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String route;

  const _NavDestination(
    this.tab,
    this.icon,
    this.selectedIcon,
    this.label,
    this.route,
  );
}
