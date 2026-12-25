import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/models/trip_departure.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart'
    if (dart.library.html) 'package:wereda_connect/core/sync/sync_queue_web.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/trip_listing/domain/trip_change_waiting.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/create_trip_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/trip_detail_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_card.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/layout/breakpoints.dart';
import 'package:wereda_connect/shared/navigation/role_nav_bar.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/account_menu.dart';
import 'package:wereda_connect/shared/widgets/fieldway_lists.dart';
import 'package:wereda_connect/shared/widgets/offline_banner.dart';
import 'package:wereda_connect/shared/widgets/place_selector.dart';
import 'package:wereda_connect/shared/widgets/role_sketch.dart';

/// Which of the trucker's own trips My Trips lists (the pill switch, as
/// My Crops has Active, Reserved and Sold). Only what is shown changes: the
/// trips are the ones the bloc loaded.
enum TripListFilter {
  all,
  open,
  onTheRoad,
  delivered,

  /// WC-281: Lite's one tab for every trip that is no longer open. Lite has
  /// no booking, transit or delivery state.
  closed;

  bool matches(Trip trip) => switch (this) {
        TripListFilter.all => true,
        TripListFilter.open =>
          trip.status == TripStatus.open || trip.status == TripStatus.matched,
        TripListFilter.onTheRoad => trip.status == TripStatus.inTransit,
        TripListFilter.delivered => trip.status == TripStatus.delivered,
        TripListFilter.closed =>
          trip.status != TripStatus.open && trip.status != TripStatus.matched,
      };
}

/// The trips list, in the language of the My Crops board (MyCropsM): page
/// header (person · place, the 42 px title, the role's sketch), for the
/// trucker the status pill switch, the route filter, then one [TripCard]
/// per trip (the first one raised) inside the phone-width column at every
/// window size.
///
/// A trucker sees only their own trips and may cancel an open one here; a
/// buyer sees every open trip from every trucker (CLAUDE.md visibility).
///
/// When [embedded] is true, the screen omits its own Scaffold and back
/// arrow so it can live inside the adaptive shell as a tab child. A parent
/// that already draws the page header (the Market's Transport segment)
/// passes [showHeader] false.
class BrowseTripsScreen extends StatefulWidget {
  final bool embedded;
  final bool showHeader;

  const BrowseTripsScreen({
    this.embedded = false,
    this.showHeader = true,
    super.key,
  });

  @override
  State<BrowseTripsScreen> createState() => _BrowseTripsScreenState();
}

class _BrowseTripsScreenState extends State<BrowseTripsScreen> {
  final _fromWoredaFilterController = TextEditingController();
  final _toWoredaFilterController = TextEditingController();

  /// The trucker's status pill; a buyer's list has no switch.
  TripListFilter _filter = TripListFilter.all;

  /// FUP-541 (My Trips): the trucker's own trips with a change that has not
  /// reached the server yet (the phone's sync queue), and which. A waiting
  /// create says "Not sent yet" in place of the status, with a note under
  /// the list that buyers do not see it yet, as My Crops does (BUG-36). A
  /// waiting cancel, start or delivery keeps the status with a small mark,
  /// and a neutral note: the server holds the trip. A create refused for
  /// good (FUP-693) says "Not accepted", with a note to cancel it and post
  /// it again. Always empty on web, which keeps no queue, and for a buyer.
  Map<String, TripChangeWaiting> _notSent = const {};
  int _notSentReads = 0;
  StreamSubscription<({int pending, int failed})>? _queueSub;

  @override
  void initState() {
    super.initState();
    _loadTrips();
    _watchNotSent();
  }

  /// Reads [_notSent] when the list paints (the bloc listener in [build])
  /// and again whenever the phone's queue changes, so a mark goes once its
  /// trip was sent.
  void _watchNotSent() {
    if (!_isOwnerMode || kIsWeb) return;
    try {
      _queueSub = context.read<SyncQueue>().watchCounts().listen(
            (_) => _loadNotSent(),
            onError: (Object _) {},
          );
    } on Object {
      // No queue above this screen (widget tests): read with the list only.
    }
  }

  Future<void> _loadNotSent() async {
    if (!_isOwnerMode || !mounted) return;
    final read = ++_notSentReads;
    final Map<String, TripChangeWaiting> waiting;
    try {
      final bloc = context.read<TripListingBloc>();
      final state = bloc.state;
      if (state is! TripsLoaded) return;
      final truckerId = _getTruckerId();
      // One read of the queue for the whole list, own trips only.
      waiting = await bloc.repository.changesWaiting([
        for (final trip in state.trips)
          if (truckerId != null && trip.truckerId == truckerId) trip.tripId,
      ]);
    } on Object catch (e) {
      // Secondary detail: the cards stay without the mark.
      debugPrint('[MyTrips] queue read failed: $e');
      return;
    }
    if (!mounted || read != _notSentReads) return;
    if (!mapEquals(waiting, _notSent)) setState(() => _notSent = waiting);
  }

  @override
  void dispose() {
    _queueSub?.cancel();
    _fromWoredaFilterController.dispose();
    _toWoredaFilterController.dispose();
    super.dispose();
  }

  UserRole _getRole() {
    final authState = context.read<AuthBloc>().state;
    if (authState is AuthAuthenticated) {
      return authState.role;
    }
    return UserRole.farmer;
  }

  bool get _isOwnerMode => _getRole() == UserRole.trucker;

  void _loadTrips() {
    final authState = context.read<AuthBloc>().state;
    if (authState is AuthAuthenticated) {
      if (authState.role == UserRole.trucker) {
        context.read<TripListingBloc>().add(
              LoadTrips(truckerId: authState.userId),
            );
      } else {
        context.read<TripListingBloc>().add(
              const LoadOpenTrips(),
            );
      }
    }
  }

  String? _getTruckerId() {
    final authState = context.read<AuthBloc>().state;
    if (authState is AuthAuthenticated) {
      return authState.userId;
    }
    return null;
  }

  void _applyFilters() {
    final fromWoreda = _fromWoredaFilterController.text.trim();
    final toWoreda = _toWoredaFilterController.text.trim();

    if (_isOwnerMode) {
      final truckerId = _getTruckerId();
      if (truckerId == null) return;
      context.read<TripListingBloc>().add(
            FilterTrips(
              truckerId: truckerId,
              fromWoreda: fromWoreda.isNotEmpty ? fromWoreda : null,
              toWoreda: toWoreda.isNotEmpty ? toWoreda : null,
            ),
          );
    } else {
      context.read<TripListingBloc>().add(
            LoadOpenTrips(
              fromWoreda: fromWoreda.isNotEmpty ? fromWoreda : null,
              toWoreda: toWoreda.isNotEmpty ? toWoreda : null,
            ),
          );
    }
  }

  /// Cancel Trip from the card asks first, like the detail screen does.
  void _confirmCancel(Trip trip) {
    final l10n = AppLocalizations.of(context)!;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.cancelTrip),
        content: Text(l10n.cancelTripConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.listsKeepTrip),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              final truckerId = _getTruckerId();
              if (truckerId == null) return;
              context.read<TripListingBloc>().add(
                    CancelTrip(tripId: trip.tripId, truckerId: truckerId),
                  );
            },
            style: TextButton.styleFrom(foregroundColor: AppTheme.statusError),
            child: Text(l10n.cancelTrip),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(AppLocalizations l10n) {
    final authState = context.read<AuthBloc>().state;
    final isOwner = _isOwnerMode;
    final header = FwPageHeader(
      padding: EdgeInsets.zero,
      eyebrow: fwPersonPlaceEyebrow(
        authState,
        isOwner ? l10n.trucker : l10n.marketTransport,
      ),
      title: isOwner ? l10n.myTrips : l10n.trips,
      // The viewer's own sketch: the truck on My Trips, the scale when a
      // buyer browses every trip.
      sketchRole: _getRole(),
      trailing: const HeaderActions(),
    );
    // A tab child draws under the status bar; a pushed screen has SafeArea.
    final top = widget.embedded ? MediaQuery.paddingOf(context).top : 0.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16 + top, 20, 12),
      child: widget.embedded
          ? header
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FwSquareButton(
                  onTap: () => Navigator.of(context).maybePop(),
                  semanticLabel:
                      MaterialLocalizations.of(context).backButtonTooltip,
                  child: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 20,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: header),
              ],
            ),
    );
  }

  Widget _buildFilters(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: PlaceSelector(
              controller: _fromWoredaFilterController,
              hintText: l10n.listsRouteFrom,
              prefixIcon: Icons.trip_origin,
              // The round search button beside the fields is the search.
              showSearchIcon: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              // Selecting a suggestion applies the filter immediately;
              // free text is still applied via the search button.
              onPlaceSelected: (_) => _applyFilters(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: PlaceSelector(
              controller: _toWoredaFilterController,
              hintText: l10n.listsRouteTo,
              prefixIcon: Icons.place_outlined,
              showSearchIcon: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              onPlaceSelected: (_) => _applyFilters(),
            ),
          ),
          const SizedBox(width: 8),
          FwSquareButton(
            onTap: _applyFilters,
            semanticLabel: l10n.filterByRoute,
            child: const Icon(
              Icons.search,
              size: 22,
              color: AppTheme.ink,
            ),
          ),
        ],
      ),
    );
  }

  /// The trucker's pill switch over the list, with how many trips are open
  /// and on the road.
  Widget _buildStatusSwitch(AppLocalizations l10n, List<Trip> trips) {
    int count(TripListFilter f) => trips.where(f.matches).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
      child: FwSegmented<TripListFilter>(
        key: const Key('my_trips_status_switch'),
        segments: [
          FwSegment(value: TripListFilter.all, label: l10n.all),
          FwSegment(
            value: TripListFilter.open,
            label: l10n.tripStatusOpen,
            count: count(TripListFilter.open),
          ),
          if (Environment.lite)
            FwSegment(
              value: TripListFilter.closed,
              label: l10n.liteTripsClosed,
            )
          else ...[
            FwSegment(
              value: TripListFilter.onTheRoad,
              label: l10n.tripStatusInTransit,
              count: count(TripListFilter.onTheRoad),
            ),
            FwSegment(
              value: TripListFilter.delivered,
              label: l10n.tripStatusDelivered,
            ),
          ],
        ],
        selected: _filter,
        onChanged: (value) => setState(() => _filter = value),
      ),
    );
  }

  Widget _buildEmpty(AppLocalizations l10n, {String? detail}) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The large drawing is for empty states only (the canvas's
            // sketch rules); it hides itself with large text.
            if (RoleSketch.sketchesShown(context)) ...[
              RoleSketch.emptyState(role: _getRole(), width: 160),
              const SizedBox(height: 20),
            ],
            Text(
              l10n.noTripsFound,
              style: FwText.cardTitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              detail ?? l10n.dataWillSyncWhenOnline,
              style: FwText.body,
              textAlign: TextAlign.center,
            ),
            if (detail != null) ...[
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _loadTrips,
                child: Text(l10n.retry),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildList(AppLocalizations l10n, List<Trip> read) {
    final isOwner = _isOwnerMode;
    // FUP-608: My Trips shows only the signed-in trucker's own trips. The
    // list bloc is app-wide, so right after an admin changed a buyer to a
    // trucker it can still hold the buyer's list of every trucker's trips
    // until My Trips' own load lands.
    final truckerId = _getTruckerId();
    final loaded = isOwner
        ? [
            for (final trip in read)
              if (truckerId != null && trip.truckerId == truckerId) trip,
          ]
        : read;
    if (loaded.isEmpty) return _buildEmpty(l10n);
    // L-7: My Trips keeps the trips whose day passed, after the ones still
    // ahead and marked "Date passed"; buyers are never sent them.
    final now = DateTime.now();
    final ordered = isOwner ? upcomingTripsFirst(loaded, now) : loaded;
    // The pill only narrows what the trucker's own list shows.
    final trips = isOwner ? ordered.where(_filter.matches).toList() : ordered;
    // The last row is the note the boards end their lists with: who else
    // sees these trips.
    final privacy = FwInfoNote(
      icon: Icons.lock_outline,
      text: l10n.listsMyTripsPrivacyNote,
    );
    // FUP-541: never claim buyers find a trip that is on this phone only;
    // a waiting cancel, start or delivery gets the neutral note.
    final shown = <TripChangeWaiting?>{
      if (isOwner)
        for (final t in trips) _notSent[t.tripId],
    };
    final note = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: !isOwner
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(l10n.listsAllTripsNote, style: FwText.body),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shown.contains(TripChangeWaiting.refused)) ...[
                  FwInfoNote(
                    key: const Key('my_trips_not_accepted_note'),
                    icon: Icons.error_outline,
                    text: l10n.myTripsNotAcceptedNote,
                    background: AppTheme.statusErrorContainer,
                    foreground: AppTheme.onStatusErrorContainer,
                  ),
                  const SizedBox(height: 10),
                ],
                if (shown.contains(TripChangeWaiting.create)) ...[
                  FwInfoNote(
                    key: const Key('my_trips_not_sent_note'),
                    icon: Icons.cloud_upload_outlined,
                    text: l10n.myTripsNotSentNote,
                    background: AppTheme.orangeTint,
                    foreground: AppTheme.orangeInk,
                  ),
                  const SizedBox(height: 10),
                ],
                if (shown.contains(TripChangeWaiting.statusChange)) ...[
                  FwInfoNote(
                    key: const Key('my_trips_change_not_sent_note'),
                    icon: Icons.cloud_upload_outlined,
                    text: l10n.myTripsChangeNotSentNote,
                  ),
                  const SizedBox(height: 10),
                ],
                privacy,
              ],
            ),
    );
    final list = RefreshIndicator(
      onRefresh: () async {
        _loadTrips();
      },
      child: ListView.builder(
        padding: const EdgeInsets.only(
          top: 4,
          bottom: Breakpoints.fabClearance,
        ),
        itemCount: trips.length + 1,
        itemBuilder: (context, index) {
          if (index == trips.length) {
            // A pill with nothing under it says so above the note.
            if (trips.isNotEmpty) return note;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  child: Text(l10n.noTripsFound, style: FwText.body),
                ),
                note,
              ],
            );
          }
          final trip = trips[index];
          return TripCard(
            trip: trip,
            // The list leads with its first card, as My Crops does.
            lead: index == 0,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (context) => TripDetailScreen(trip: trip),
                ),
              );
            },
            onCancel: isOwner ? () => _confirmCancel(trip) : null,
            departureDayPassed: isOwner && tripHasLeft(trip, now),
            // Every trucker's trips: say whose truck it is (SIM-33).
            showTrucker: !isOwner,
            notSent: isOwner ? _notSent[trip.tripId] : null,
          );
        },
      ),
    );
    if (!isOwner) return list;
    return Column(
      children: [
        _buildStatusSwitch(l10n, ordered),
        Expanded(child: list),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final column = Column(
      children: [
        if (widget.showHeader || !widget.embedded) _buildHeader(l10n),
        const OfflineBanner(),
        _buildFilters(l10n),
        Expanded(
          child: BlocListener<TripListingBloc, TripListingState>(
            // FUP-541: the trucker's list just painted; mark the trips not
            // sent yet.
            listenWhen: (_, state) => _isOwnerMode && state is TripsLoaded,
            listener: (_, __) => _loadNotSent(),
            child: BlocBuilder<TripListingBloc, TripListingState>(
              builder: (context, state) {
                if (state is TripListingLoading) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (state is TripListingError) {
                  return _buildEmpty(
                    l10n,
                    detail: localizeLoadError(state.code, l10n),
                  );
                }
                if (state is TripsLoaded) return _buildList(l10n, state.trips);
                // Initial state
                return _buildEmpty(l10n);
              },
            ),
          ),
        ),
      ],
    );

    final content = Stack(
      children: [
        FwContentWidth(child: column),
        // Post Trip for a trucker who reached the list outside the shell
        // (the shell draws its own create button when embedded).
        if (_isOwnerMode && !widget.embedded)
          Positioned(
            left: 0,
            right: 0,
            bottom: 16,
            child: Center(
              child: RoleCreateButton(
                role: UserRole.trucker,
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const CreateTripScreen(),
                    ),
                  );
                  _loadTrips();
                },
              ),
            ),
          ),
      ],
    );

    // A trip created/started/delivered from the shell FAB or a detail screen
    // leaves this still-mounted list stale (the embedded tab doesn't re-run
    // initState). Re-load so the new/changed trip appears immediately instead
    // of the empty "No trips found" placeholder.
    final withRefresh = BlocListener<TripListingBloc, TripListingState>(
      listenWhen: (previous, current) =>
          current is TripCreated ||
          current is TripStarted ||
          current is TripDelivered,
      listener: (context, state) => _loadTrips(),
      child: content,
    );

    return widget.embedded
        ? withRefresh
        : Scaffold(body: SafeArea(child: withRefresh));
  }
}
