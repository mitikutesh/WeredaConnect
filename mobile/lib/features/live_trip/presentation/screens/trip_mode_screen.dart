import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import 'package:wereda_connect/core/models/trip_capacity.dart';
import 'package:wereda_connect/core/utils/etb_format.dart';
import 'package:wereda_connect/core/models/delivery.dart';
import 'package:wereda_connect/core/models/order_delivery_location.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/utils/date_locale.dart';
import 'package:wereda_connect/core/utils/ethiopia_time.dart';
import 'package:wereda_connect/core/utils/ethiopian_clock.dart';
import 'package:wereda_connect/core/utils/party_name.dart';
import 'package:wereda_connect/features/crop_listing/domain/models/crop_type.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/dropoff_handoff_store.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/handoff_routes.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/widgets/delivery_card.dart';
import 'package:wereda_connect/features/live_trip/data/trip_plan_loader.dart';
import 'package:wereda_connect/features/live_trip/domain/check_in_engine.dart';
import 'package:wereda_connect/features/live_trip/domain/models/delivery_track.dart';
import 'package:wereda_connect/features/live_trip/domain/repositories/base_track_repository.dart';
import 'package:wereda_connect/features/live_trip/domain/sharing_state.dart';
import 'package:wereda_connect/features/live_trip/domain/trip_plan.dart';
import 'package:wereda_connect/features/live_trip/presentation/check_in_engine_of.dart';
import 'package:wereda_connect/features/live_trip/presentation/live_trip_text.dart';
import 'package:wereda_connect/features/live_trip/presentation/widgets/live_trip_parts.dart';
import 'package:wereda_connect/features/live_trip/presentation/widgets/pause_sheet.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/clock_text.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';

/// Opens a screen for one delivery of the trip (tests replace it).
typedef TripStopAction = Future<void> Function(
  BuildContext context,
  Delivery delivery,
);

/// Reads the track of one delivery (the server's distance left and arrival
/// window for the next drop-off); null when it cannot be read.
typedef TripStopTrackReader = Future<DeliveryTrack?> Function(
  String deliveryId,
);

/// Trip mode (LT-09, live-trip.md section 4; the Trucker · Trip mode board,
/// TruckerTripModeM): the trucker's own screen for the one trip the phone
/// shares for. One white page: the trip (day, orders, load in kilograms,
/// route), the sand sharing card with the last and next check-in, Pause and
/// the orange Check in now with when the next one is due; the raised next
/// stop with Call, I've arrived and the QR; the stop list with names (the
/// trucker is a party to every order), the pay for the trip, and while
/// offline how many check-ins wait on the phone. Every time is on the
/// viewer's clock (LT-03).
///
/// It reads the check-in engine (the same one on web, where check-ins run
/// only while the page is visible) and the trip through the app's
/// repositories. A position never appears here or on any trip row.
///
/// [tripId] opens a trip the phone does not share for (T-2: the home card of
/// a trip with a load on board or a pickup due); without it the screen
/// follows the engine's trip. A sharing trip can be stopped (T-5).
class TripModeScreen extends StatefulWidget {
  const TripModeScreen({
    super.key,
    this.tripId,
    this.engine,
    this.loader,
    this.connectivity,
    this.now,
    this.onScanPickup,
    this.onShowDropoffQr,
    this.trackOf,
  });

  /// The server's estimate for a drop-off still to do (the next one, and
  /// the later ones whose load is on the truck). Defaults to the app's
  /// track repository (as the home trip card reads it); nothing is shown
  /// without one or offline.
  final TripStopTrackReader? trackOf;

  /// The trip to show; defaults to the one the engine shares for.
  final String? tripId;

  /// Defaults to the app's engine.
  final CheckInEngine? engine;

  /// Defaults to one over the app-wide blocs' repositories.
  final TripPlanLoader? loader;

  /// Defaults to the platform's connectivity.
  final ConnectivitySource? connectivity;

  /// The clock the pause sheet counts from.
  final DateTime Function()? now;

  /// Scan the farmer's QR at a pickup. Defaults to the QR scan screen.
  final TripStopAction? onScanPickup;

  /// Show the drop-off QR to the buyer (T-3). Defaults to [openDropoffQr].
  final TripStopAction? onShowDropoffQr;

  @override
  State<TripModeScreen> createState() => _TripModeScreenState();
}

class _TripModeScreenState extends State<TripModeScreen> {
  CheckInEngine? _engine;
  late final TripPlanLoader _loader;
  CheckInStatus _status = const CheckInStatus();
  StreamSubscription<CheckInStatus>? _statusSub;
  StreamSubscription<List<ConnectivityResult>>? _netSub;
  bool _offline = false;

  TripPlan? _plan;

  /// The tracks of the drop-offs still to do, by delivery id: the next
  /// stop's distance and time, the later stops' arrival windows.
  Map<String, DeliveryTrack> _stopTracks = const {};

  /// The most drop-offs one load of the page asks the server about.
  static const _maxStopTracks = 6;
  bool _loading = false;
  bool _loadFailed = false;
  String? _planTripId;

  /// A check-in, a pause or a start the trucker asked for is running (a fix
  /// can take up to a minute). Local, so no shared state grays a button.
  bool _busy = false;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _engine = widget.engine ?? checkInEngineOf(context);
    _loader = widget.loader ??
        TripPlanLoader(
          trips: context.read<TripListingBloc>().repository,
          deliveries: context.read<DeliveryBloc>().repository,
          orders: context.read<OrderBloc>().repository,
          handoffs: SecureDropoffHandoffStore(),
        );
    _status = _engine?.status ?? const CheckInStatus();
    _statusSub = _engine?.statusStream.listen((status) {
      if (!mounted) return;
      setState(() => _status = status);
      if (_shownTripId != _planTripId) _reload();
    });
    _watchNetwork(widget.connectivity ?? PlatformConnectivitySource());
    _planTripId = _shownTripId;
    if (_planTripId != null) {
      _loading = true;
      unawaited(_fetch(_planTripId!));
    }
  }

  void _watchNetwork(ConnectivitySource source) {
    bool offline(List<ConnectivityResult> r) =>
        r.isNotEmpty && r.every((c) => c == ConnectivityResult.none);
    source.checkConnectivity().then((r) {
      if (mounted) setState(() => _offline = offline(r));
    }).catchError((Object e) {
      debugPrint('[LiveTrip] connectivity unknown: $e');
    });
    _netSub = source.onConnectivityChanged.listen(
      (r) {
        if (mounted) setState(() => _offline = offline(r));
      },
      onError: (Object e) => debugPrint('[LiveTrip] connectivity: $e'),
    );
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _netSub?.cancel();
    super.dispose();
  }

  /// The trip on screen: the one asked for, else the engine's.
  String? get _shownTripId => widget.tripId ?? _status.tripId;

  /// The sharing card's state for the trip on screen: the engine's while it
  /// is that trip's, else what the phone keeps for it (stopped, ended or
  /// scans only), else not shared yet.
  CheckInStatus get _shownStatus {
    final tripId = widget.tripId;
    if (tripId == null || _status.tripId == tripId) return _status;
    final sharing = _engine?.sharingFor(tripId);
    if (sharing != null && sharing.ended) {
      return CheckInStatus(
        tripId: tripId,
        mode: SharingMode.ended,
        stopped: sharing.stopped,
      );
    }
    if (sharing?.answer == SharingAnswer.declined) {
      return CheckInStatus(tripId: tripId, mode: SharingMode.declined);
    }
    return CheckInStatus(tripId: tripId);
  }

  void _reload() {
    final tripId = _shownTripId;
    _planTripId = tripId;
    if (tripId == null) {
      setState(() {
        _plan = null;
        _loading = false;
        _loadFailed = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    unawaited(_fetch(tripId));
  }

  Future<void> _fetch(String tripId) async {
    final userId = _engine?.userId;
    try {
      if (userId == null) throw StateError('no trucker signed in');
      final plan = await _loader.load(tripId, userId: userId);
      // LT-14: the bundled place list names each order's own drop-off.
      await loadPlacesToName(plan.stops.map((s) => s.order));
      if (!mounted || _planTripId != tripId) return;
      setState(() {
        _plan = plan;
        _loading = false;
      });
      unawaited(_readStopTracks(plan));
    } on Object catch (e) {
      debugPrint('[LiveTrip] trip plan unreadable: $e');
      if (!mounted || _planTripId != tripId) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// The server's estimates for the drop-offs still to do: the next stop
  /// when it is a drop-off (its distance left and time), and each later
  /// drop-off whose load is already on the truck (its arrival window; a
  /// load not picked up has no estimate yet). One request per delivery,
  /// all at once, at most [_maxStopTracks], once per load of the plan: no
  /// polling. The page never waits for them: offline or without an
  /// estimate a stop shows its cargo alone.
  Future<void> _readStopTracks(TripPlan plan) async {
    final next = plan.next;
    final ids = <String>[
      for (final stop in plan.stops)
        if (stop.kind == TripStopKind.dropoff &&
            !stop.isDone &&
            (identical(stop, next) ||
                stop.delivery.status == DeliveryStatus.pickedUp ||
                stop.delivery.status == DeliveryStatus.inTransit))
          stop.delivery.deliveryId,
    ].take(_maxStopTracks).toList();
    if (ids.isEmpty) return;
    final read = widget.trackOf ?? _trackFromRepository;
    final tracks = await Future.wait([
      for (final id in ids)
        () async {
          try {
            return await read(id);
          } on Object catch (e) {
            debugPrint('[LiveTrip] stop estimate unreadable: $e');
            return null;
          }
        }(),
    ]);
    if (!mounted || !identical(_plan, plan)) return;
    final found = <String, DeliveryTrack>{
      for (final (i, track) in tracks.indexed)
        if (track != null) ids[i]: track,
    };
    if (found.isEmpty) return;
    setState(() => _stopTracks = found);
  }

  Future<DeliveryTrack?> _trackFromRepository(String deliveryId) async {
    final userId = _engine?.userId;
    if (userId == null) return null;
    final BaseTrackRepository repository;
    try {
      repository = context.read<BaseTrackRepository>();
    } on ProviderNotFoundException {
      return null;
    }
    final result = await repository.fetchTrack(deliveryId, userId: userId);
    return result.track;
  }

  Future<void> _refresh() async {
    final engine = _engine;
    if (engine != null) await engine.refresh();
    if (mounted) _reload();
  }

  void _snack(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  /// [recorded] for a fix, else why there is none, with Open settings on
  /// the phone for a location blocked for good (FUP-447).
  void _snackResult(
    CheckInEngine engine,
    CheckInResult result,
    AppLocalizations l10n, {
    required String recorded,
  }) {
    final message = checkInResultMessage(
      l10n,
      result,
      recorded: recorded,
      isWeb: kIsWeb,
    );
    _snack(
      message.text,
      action: message.offerSettings
          ? SnackBarAction(
              key: const Key('trip_mode_location_settings'),
              label: l10n.checkInOpenSettings,
              onPressed: () => engine.openLocationSettings().ignore(),
            )
          : null,
    );
  }

  Future<void> _run(Future<void> Function(CheckInEngine engine) action) async {
    final engine = _engine;
    if (engine == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(engine);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkIn({required bool arrived}) => _run((engine) async {
        final l10n = AppLocalizations.of(context)!;
        final result = await (arrived ? engine.arrived() : engine.checkInNow());
        if (mounted) {
          _snackResult(
            engine,
            result,
            l10n,
            recorded: l10n.tripModeCheckInSaved,
          );
        }
      });

  Future<void> _pause() async {
    final choice = await showPauseSheet(context, now: _now());
    if (choice == null || !mounted) return;
    await _run((engine) async {
      final l10n = AppLocalizations.of(context)!;
      final until = choice.untilFrom(_now());
      if (until == null) return;
      final paused = await engine.pause(until);
      if (!paused && mounted) _snack(l10n.tripModeNotSharing);
    });
  }

  Future<void> _resume() => _run((engine) => engine.resume());

  Future<void> _share() => _run((engine) async {
        final tripId = _shownTripId;
        if (tripId == null) return;
        final l10n = AppLocalizations.of(context)!;
        final result = await engine.start(tripId);
        if (!mounted) return;
        _snackResult(
          engine,
          result,
          l10n,
          recorded: l10n.liveTripSharingStarted,
        );
      });

  /// Stop sharing (T-5), after the trucker confirmed what it costs.
  Future<void> _stop() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.tripModeStopSharingTitle),
        content: Text(l10n.tripModeStopSharingBody),
        actions: [
          TextButton(
            key: const Key('trip_mode_stop_cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const Key('trip_mode_stop_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.statusError,
            ),
            child: Text(l10n.tripModeStopSharing),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run((engine) => engine.stop());
  }

  Future<void> _scanPickup(Delivery delivery) async {
    final open = widget.onScanPickup ?? openPickupScan;
    await open(context, delivery);
    if (mounted) _reload();
  }

  Future<void> _showDropoffQr(Delivery delivery) async {
    final open = widget.onShowDropoffQr ??
        (BuildContext context, Delivery d) =>
            openDropoffQr(context, d, userId: _engine?.userId ?? '');
    await open(context, delivery);
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final clock = clockFormatOf(context);
    final plan = _plan;
    final hasTrip = _shownTripId != null;
    final status = _shownStatus;
    final next = plan?.next;
    // The server's estimate belongs to the stop it was read for.
    final nextTrack =
        next == null ? null : _stopTracks[next.delivery.deliveryId];

    // The Trucker · Trip mode board (TruckerTripModeM): one white page.
    // The trip, its sharing on a sand card with the one orange action
    // (Check in now), the next stop raised, the stops and the pay.
    return Scaffold(
      backgroundColor: AppTheme.ground,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              FwContentWidth(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TripHeader(plan: plan),
                      const SizedBox(height: 16),
                      _SharingCard(
                        status: status,
                        clock: clock,
                        busy: _busy,
                        onPause: _pause,
                        onResume: _resume,
                        onCheckIn: () => _checkIn(arrived: false),
                        onShare: _share,
                        onStop: _stop,
                      ),
                      if (_offline) ...[
                        const SizedBox(height: 12),
                        _OfflineCheckIns(unsent: status.unsent),
                      ],
                      if (hasTrip) ...[
                        if (_loading && plan == null)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_loadFailed && plan == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: _LoadFailed(onRetry: _reload),
                          )
                        else if (plan != null) ...[
                          if (next != null) ...[
                            const SizedBox(height: 16),
                            _NextStopCard(
                              stop: next,
                              place: _stopPlace(
                                next,
                                plan.trip?.toWoreda,
                                context,
                              ),
                              viewerId: _engine?.userId ?? '',
                              canCheckIn: status.mode == SharingMode.live ||
                                  status.mode == SharingMode.paused,
                              busy: _busy,
                              track: nextTrack,
                              clock: clock,
                              onArrived: () => _checkIn(arrived: true),
                              onScanPickup: _scanPickup,
                              onShowDropoffQr: _showDropoffQr,
                            ),
                          ],
                          const SizedBox(height: 18),
                          _StopList(
                            plan: plan,
                            clock: clock,
                            tracks: _stopTracks,
                          ),
                          if (plan.pay != null) ...[
                            const SizedBox(height: 16),
                            _PayRow(pay: plan.pay!),
                          ],
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whole kilograms of a load kept in quintals, with grouped thousands.
String _kgOfQuintals(double quintals) =>
    NumberFormat('#,##0').format((quintals * kgPerQuintal).round());

/// The round back button beside the day, the number of orders and the load
/// (kilograms first, the quintals after in parentheses) over "Meki → Addis
/// Ababa" (the board's header); the screen's name until the trip is read.
class _TripHeader extends StatelessWidget {
  const _TripHeader({required this.plan});

  final TripPlan? plan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final trip = plan?.trip;
    String? sub;
    String? quintals;
    String title = l10n.tripModeTitle;
    if (trip != null) {
      final departure = dayInEthiopia(trip.departureDate);
      final today = dayInEthiopia(DateTime.now().toUtc());
      final day = DateUtils.isSameDay(departure, today)
          ? l10n.homeToday
          : formatMonthDay(departure);
      final capacity = trip.capacity;
      final loaded =
          (capacity - tripRoomLeft(trip)).clamp(0, capacity).toDouble();
      sub = [
        day,
        l10n.tripModeOrders(plan!.orderCount),
        if (capacity > 0)
          l10n.tripKgOfKg(_kgOfQuintals(loaded), _kgOfQuintals(capacity)),
      ].join(' · ');
      if (capacity > 0) {
        quintals = '(${l10n.detailBookedOf(
          quintalsNumberText(loaded),
          quintalsNumberText(capacity),
        )})';
      }
      title = '${trip.fromWoreda} → ${trip.toWoreda}';
    }
    return Row(
      children: [
        // The board's round Back on paper (the live trip parts' own back
        // button is a square over a map).
        FwSquareButton(
          key: const Key('live_trip_back'),
          semanticLabel: l10n.back,
          onTap: () => Navigator.of(context).maybePop(),
          child: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppTheme.ink,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sub != null)
                Text(
                  quintals == null ? sub : '$sub $quintals',
                  key: const Key('trip_mode_header_load'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.slate,
                  ),
                ),
              const SizedBox(height: 2),
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    height: 1.05,
                    color: AppTheme.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sharing state with the last and next check-in, and the actions for it
/// (the board's sand card). Check in now is the page's one orange action;
/// Pause and Resume are outlined pills; the live dot is the role's colour.
class _SharingCard extends StatelessWidget {
  const _SharingCard({
    required this.status,
    required this.clock,
    required this.busy,
    required this.onPause,
    required this.onResume,
    required this.onCheckIn,
    required this.onShare,
    required this.onStop,
  });

  final CheckInStatus status;
  final ClockFormat clock;
  final bool busy;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCheckIn;
  final VoidCallback onShare;
  final VoidCallback onStop;

  static const _buttonText = TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontFamilyFallback: AppTheme.ethiopicFontFallback,
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final role = context.roleColors.primary;
    const titleStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.15,
      color: AppTheme.ink,
    );
    const subStyle = TextStyle(fontSize: 14, color: AppTheme.inkSoft);
    const smallStyle = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: AppTheme.inkSoft,
    );

    Widget header({
      required Widget leading,
      required String title,
      required String subtitle,
      Widget? action,
    }) =>
        Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: titleStyle),
                  const SizedBox(height: 2),
                  Text(subtitle, style: subStyle),
                ],
              ),
            ),
            if (action != null) ...[const SizedBox(width: 8), action],
          ],
        );

    final privacy = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.visibility_outlined,
            size: 15,
            color: AppTheme.inkSoft,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(l10n.tripModePrivacy, style: smallStyle)),
      ],
    );

    // The one orange action of the page (the theme's pill), 48 tall here.
    final checkIn = FilledButton.icon(
      key: const Key('trip_mode_check_in'),
      onPressed: busy ? null : onCheckIn,
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.ink,
              ),
            )
          : const Icon(Icons.my_location, size: 18),
      label: Text(l10n.tripModeCheckInNow),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
    );

    // What the button does, and when the next one is due: the engine's own
    // next cadence fix ([CheckInStatus.nextCheckInAt]), never a made-up
    // time. While paused or before a first schedule only the first part.
    final next = status.mode == SharingMode.live ? status.nextCheckInAt : null;
    final checkInNote = Text(
      [
        l10n.tripModeCheckInSends,
        if (next != null) l10n.tripModeNextDueBy(clock.time(next)),
      ].join(' '),
      key: const Key('trip_mode_check_in_note'),
      style: const TextStyle(fontSize: 13, color: AppTheme.slate),
    );

    OutlinedButton pillButton(
      Key key,
      IconData icon,
      String label,
      VoidCallback onTap,
    ) =>
        OutlinedButton.icon(
          key: key,
          onPressed: busy ? null : onTap,
          icon: Icon(icon, size: 14),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: AppTheme.ink,
            side: const BorderSide(color: AppTheme.ink),
            minimumSize: const Size(48, 44),
            padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
            textStyle: _buttonText,
          ),
        );

    // T-5: stop sharing for this trip, under the check-in.
    final stop = TextButton.icon(
      key: const Key('trip_mode_stop'),
      onPressed: busy ? null : onStop,
      icon: const Icon(Icons.location_off_outlined, size: 18),
      label: Text(l10n.tripModeStopSharing),
      style: TextButton.styleFrom(
        foregroundColor: AppTheme.inkSoft,
        minimumSize: const Size.fromHeight(48),
        textStyle: _buttonText,
      ),
    );

    // The live dot with its halo, in the role's colour.
    final liveDot = SizedBox(
      width: 20,
      height: 20,
      child: Stack(
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: role.withValues(alpha: 0.2),
            ),
            child: const SizedBox(width: 20, height: 20),
          ),
          DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: role),
            child: const SizedBox(width: 12, height: 12),
          ),
        ],
      ),
    );

    final children = switch (status.mode) {
      SharingMode.live => [
          header(
            leading: liveDot,
            title: l10n.tripModeSharingLive,
            subtitle: _lastAndNext(l10n),
            action: pillButton(
              const Key('trip_mode_pause'),
              Icons.pause,
              l10n.tripModePause,
              onPause,
            ),
          ),
          const SizedBox(height: 10),
          privacy,
          const SizedBox(height: 10),
          checkIn,
          const SizedBox(height: 10),
          checkInNote,
          stop,
        ],
      SharingMode.paused => [
          header(
            leading: const Icon(Icons.pause_circle, color: AppTheme.inkSoft),
            title: l10n.tripModePausedTitle,
            subtitle: l10n.tripModePausedUntil(clock.time(status.pausedUntil!)),
            action: pillButton(
              const Key('trip_mode_resume'),
              Icons.play_arrow,
              l10n.tripModeResume,
              onResume,
            ),
          ),
          const SizedBox(height: 10),
          privacy,
          const SizedBox(height: 10),
          checkIn,
          const SizedBox(height: 10),
          checkInNote,
          stop,
        ],
      SharingMode.declined => [
          header(
            leading: const Icon(Icons.qr_code_2, color: AppTheme.inkSoft),
            title: l10n.tripModeScansOnlyTitle,
            subtitle: l10n.tripModeScansOnlyText,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('trip_mode_share'),
            onPressed: busy ? null : onShare,
            icon: const Icon(Icons.share_location, size: 18),
            label: Text(l10n.liveTripConsentShare),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      SharingMode.ended => [
          header(
            leading: Icon(
              status.stopped ? Icons.location_off_outlined : Icons.check_circle,
              color: AppTheme.inkSoft,
            ),
            title: status.stopped
                ? l10n.tripModeStoppedTitle
                : l10n.tripModeEndedTitle,
            subtitle: status.stopped
                ? l10n.tripModeStoppedText
                : l10n.tripModeEndedText,
          ),
        ],
      SharingMode.off => [
          header(
            leading: const Icon(
              Icons.local_shipping_outlined,
              color: AppTheme.inkSoft,
            ),
            title: l10n.tripModeTitle,
            // A trip opened from the home card that shares nothing yet.
            subtitle: status.tripId != null
                ? l10n.tripModeNotSharingYet
                : l10n.tripModeNoTrip,
          ),
        ],
    };

    return Container(
      key: Key('trip_mode_sharing_${status.mode.name}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.sand,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  /// "Last check-in 11:42 · next by 12:42".
  String _lastAndNext(AppLocalizations l10n) {
    final last = status.lastFixAt;
    final next = status.nextCheckInAt;
    final parts = [
      last == null
          ? l10n.tripModeNoCheckInYet
          : l10n.tripModeLastCheckIn(clock.time(last)),
      if (next != null) l10n.tripModeNextBy(clock.time(next)),
    ];
    return parts.join(' · ');
  }
}

/// "Crop · 1,000 kg" of a stop's order, or null when the order is unknown.
String? _cargo(TripStop stop, AppLocalizations l10n) {
  final order = stop.order;
  if (order == null) return null;
  final kg = NumberFormat('#,##0').format(order.quantity);
  return '${CropType.labelFor(order.cropType, l10n)} · '
      '${l10n.quantityKg(kg)}';
}

/// LT-14: the town a drop-off stop names: its order's own drop-off place
/// when the server sent the point (to the order's trucker while the money is
/// held) and the place list is loaded, else the trip's destination
/// ([tripPlace]).
String? _stopPlace(TripStop stop, String? tripPlace, BuildContext context) {
  final point = stop.dropoffPoint;
  final places = PlaceRepository.instance;
  if (point != null && places.isLoaded) {
    final place = places.nearestTo(point.latitude, point.longitude);
    if (place != null) {
      return place.displayName(Localizations.localeOf(context).languageCode);
    }
  }
  return tripPlace;
}

/// Who and where a stop is: the farmer at a pickup, the buyer (and the
/// drop-off town, [_stopPlace]) at a drop-off.
String _stopName(TripStop stop, String? place, AppLocalizations l10n) =>
    switch (stop.kind) {
      TripStopKind.pickup => partyDisplayName(stop.delivery.farmerName, l10n),
      TripStopKind.dropoff => [
          partyDisplayName(stop.delivery.buyerName, l10n),
          if (place != null && place.isNotEmpty) place,
        ].join(', '),
    };

/// The next stop on the raised card, with I've arrived (outlined) and the
/// QR scan at a pickup or the drop-off QR for the buyer (T-3) in black; a
/// Call pill for the stop's party once the order's contact is open. When
/// the server has an estimate for a drop-off ([track]), the distance left
/// and the arrival time follow the cargo, the time in the role's colour.
class _NextStopCard extends StatelessWidget {
  const _NextStopCard({
    required this.stop,
    required this.place,
    required this.viewerId,
    required this.canCheckIn,
    required this.busy,
    required this.track,
    required this.clock,
    required this.onArrived,
    required this.onScanPickup,
    required this.onShowDropoffQr,
  });

  final TripStop stop;
  final String? place;
  final String viewerId;
  final bool canCheckIn;
  final bool busy;

  /// The next drop-off's track (the server's distance left and arrival
  /// window); null at a pickup, offline, or when the server has none.
  final DeliveryTrack? track;
  final ClockFormat clock;
  final VoidCallback onArrived;
  final void Function(Delivery delivery) onScanPickup;
  final void Function(Delivery delivery) onShowDropoffQr;

  static const _actionText = TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontFamilyFallback: AppTheme.ethiopicFontFallback,
    fontSize: 15,
    fontWeight: FontWeight.w800,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final pickup = stop.kind == TripStopKind.pickup;
    final cargo = _cargo(stop, l10n);
    final order = stop.order;
    final partyId = pickup ? stop.delivery.farmerId : stop.delivery.buyerId;
    final partyName =
        pickup ? stop.delivery.farmerName : stop.delivery.buyerName;
    final canCall = order != null && canContactParty(order, viewerId, partyId);
    final km = track?.remainingKm;
    final eta = track?.eta;
    final facts = [
      if (cargo != null) cargo,
      if (km != null) l10n.tripModeAboutKm(kmText(km)),
    ];

    return FwCard(
      key: const Key('trip_mode_next_stop'),
      raised: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (pickup
                              ? l10n.tripModeNextPickup
                              : l10n.tripModeNextDropoff)
                          .toUpperCase(),
                      style: FwText.sectionLabel,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _stopName(stop, place, l10n),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: AppTheme.ink,
                      ),
                    ),
                    // LT-12: the buyer's landmark, where the town says too
                    // little ("Addis Ababa").
                    if (stop.dropoffNote case final note?)
                      _DropoffNoteLine(
                        key: const Key('trip_mode_next_dropoff_note'),
                        note: note,
                        fontSize: 14,
                      ),
                    if (facts.isNotEmpty || eta != null) ...[
                      const SizedBox(height: 3),
                      // "Maize · 1,000 kg · about 16 km · 12:35": the time
                      // split out, bold, in the role's colour.
                      Text.rich(
                        TextSpan(
                          text: eta == null
                              ? facts.join(' · ')
                              : [...facts, ''].join(' · '),
                          children: [
                            if (eta != null)
                              TextSpan(
                                text: clock.time(eta.from),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: context.roleColors.primary,
                                ),
                              ),
                          ],
                        ),
                        key: const Key('trip_mode_next_facts'),
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppTheme.slate,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (canCall) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  key: const Key('trip_mode_call'),
                  onPressed: () => showPartyContact(
                    context,
                    order: order,
                    partyId: partyId,
                    name: partyName,
                    roleLabel: pickup ? l10n.farmer : l10n.buyer,
                  ),
                  icon: const Icon(Icons.phone_outlined, size: 18),
                  // A screen reader hears who is called.
                  label: Text(
                    l10n.call,
                    semanticsLabel: l10n.detailCallParty(
                      partyDisplayName(partyName, l10n),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding:
                        const EdgeInsetsDirectional.only(start: 12, end: 16),
                    textStyle: _actionText.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (canCheckIn) ...[
                Expanded(
                  child: OutlinedButton(
                    key: const Key('trip_mode_arrived'),
                    onPressed: busy ? null : onArrived,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle: _actionText,
                    ),
                    child: Text(
                      l10n.tripModeArrived,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                // Black with white ink: the second strongest button; the
                // orange stays with Check in now.
                child: FilledButton.icon(
                  key: Key(pickup ? 'trip_mode_scan' : 'trip_mode_dropoff_qr'),
                  onPressed: () => pickup
                      ? onScanPickup(stop.delivery)
                      : onShowDropoffQr(stop.delivery),
                  icon: Icon(
                    pickup ? Icons.qr_code_scanner : Icons.qr_code_2,
                    size: 18,
                  ),
                  label: Text(
                    pickup ? l10n.deliveryScanQr : l10n.deliveryShowDropoffQr,
                    textAlign: TextAlign.center,
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.ink,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: _actionText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The pickups and drop-offs of the trip on one line (the board): done
/// ones ticked on black, the next one in the role's colour, the rest a
/// dashed ring; the line is black along the done stops and the role's
/// colour up to the next one.
class _StopList extends StatelessWidget {
  const _StopList({
    required this.plan,
    required this.clock,
    required this.tracks,
  });

  final TripPlan plan;
  final ClockFormat clock;

  /// The tracks of the drop-offs still to do, by delivery id: "Next · about
  /// 12:35" on the next stop, the arrival window on the later ones.
  final Map<String, DeliveryTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final next = plan.next;
    final stops = plan.stops;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.route_outlined, size: 16, color: AppTheme.slate),
            const SizedBox(width: 8),
            Expanded(child: FwSectionLabel(l10n.tripModeStops)),
          ],
        ),
        const SizedBox(height: 10),
        for (final (i, stop) in stops.indexed)
          _StopRow(
            stop: stop,
            place: _stopPlace(stop, plan.trip?.toWoreda, context),
            isNext: identical(stop, next),
            last: i == stops.length - 1,
            lineBelow: i == stops.length - 1 || !stop.isDone
                ? null
                : identical(stops[i + 1], next)
                    ? _StopLine.toNext
                    : stops[i + 1].isDone
                        ? _StopLine.done
                        : null,
            eta: stop.kind == TripStopKind.dropoff && !stop.isDone
                ? tracks[stop.delivery.deliveryId]?.eta
                : null,
            clock: clock,
          ),
      ],
    );
  }
}

/// The line under a done stop: black to another done stop, the role's
/// colour to the next stop.
enum _StopLine { done, toNext }

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.stop,
    required this.place,
    required this.isNext,
    required this.last,
    required this.lineBelow,
    required this.eta,
    required this.clock,
  });

  final TripStop stop;
  final String? place;
  final bool isNext;
  final bool last;

  /// The line down to the next row; none under a stop still to do.
  final _StopLine? lineBelow;

  /// The server's arrival window of a drop-off still to do: its start on
  /// the next stop ("Next · about 12:35"), the whole window on a later one
  /// ("13:20-14:00").
  final TrackEta? eta;
  final ClockFormat clock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final role = context.roleColors.primary;
    final name = _stopName(stop, place, l10n);
    final title = stop.kind == TripStopKind.pickup
        ? l10n.tripModeStopPickup(name)
        : l10n.tripModeStopDropoff(name);

    final doneAt = stop.doneAt;
    final eta = this.eta;
    final String? detail;
    if (isNext) {
      detail = eta == null
          ? l10n.tripModeNextLabel
          : '${l10n.tripModeNextLabel} · '
              '${l10n.tripModeAboutTime(clock.time(eta.from))}';
    } else if (stop.isDone && stop.kind == TripStopKind.pickup) {
      detail = [
        _cargo(stop, l10n),
        if (doneAt != null) l10n.tripModeScannedAt(clock.time(doneAt)),
      ].nonNulls.join(' · ');
    } else if (stop.isDone) {
      detail =
          stop.delivery.status == DeliveryStatus.delivered && doneAt != null
              ? l10n.tripModeDeliveredAt(clock.time(doneAt))
              : deliveryStatusLabel(stop.delivery.status, l10n);
    } else {
      detail = _cargo(stop, l10n);
    }
    // The board: a later drop-off shows when the truck should get there,
    // in place of its cargo (the pickup's row already names it).
    final window = !isNext && !stop.isDone && eta != null
        ? clock.window(eta.from, eta.to)
        : null;

    final Widget marker;
    if (stop.isDone) {
      marker = Container(
        width: 22,
        height: 22,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.ink,
        ),
        child: const Icon(Icons.check, size: 13, color: Colors.white),
      );
    } else if (isNext) {
      marker = Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: role),
        child: Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
          ),
        ),
      );
    } else {
      marker = const SizedBox(
        width: 22,
        height: 22,
        child: CustomPaint(painter: _DashedRingPainter()),
      );
    }

    final line = lineBelow;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                marker,
                if (line != null)
                  Expanded(
                    child: Center(
                      child: Container(
                        width: 2,
                        color: line == _StopLine.toNext ? role : AppTheme.ink,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              constraints: BoxConstraints(minHeight: last ? 40 : 50),
              padding: EdgeInsets.only(bottom: last ? 0 : 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isNext ? FontWeight.w800 : FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                  // LT-12: the buyer's landmark under a drop-off still to do.
                  if (stop.dropoffNote case final note?)
                    _DropoffNoteLine(
                      key: const Key('trip_mode_dropoff_note'),
                      note: note,
                      fontSize: 13,
                    ),
                  if (window != null) ...[
                    const SizedBox(height: 2),
                    ClockText(
                      window,
                      key: Key(
                        'trip_mode_stop_window_${stop.delivery.deliveryId}',
                      ),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.slate,
                      ),
                    ),
                  ],
                  if (window == null &&
                      detail != null &&
                      detail.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 13,
                        color: isNext ? role : AppTheme.slate,
                        fontWeight: isNext ? FontWeight.w800 : FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// LT-12: the buyer's drop-off landmark on a trucker's stop ("Merkato, near
/// Anwar Mosque"), after a pin. The server sends it to the trucker only once
/// committed.
class _DropoffNoteLine extends StatelessWidget {
  const _DropoffNoteLine({
    required this.note,
    required this.fontSize,
    super.key,
  });

  final String note;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.place_outlined,
              size: fontSize + 2,
              color: AppTheme.inkSoft,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              note,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A stop still to do after the next one: a dashed ring (the board).
class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.fieldBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rect = (Offset.zero & size).deflate(0.75);
    const dashes = 10;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The trucker's pay for the trip (the board's outlined row), the amount
/// in the role's colour.
class _PayRow extends StatelessWidget {
  const _PayRow({required this.pay});

  final double pay;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const Key('trip_mode_pay'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.fieldBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.tripModePayTitle,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.15,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.tripModePayNote,
                  style: const TextStyle(fontSize: 14, color: AppTheme.slate),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            l10n.etbCurrency(NumberFormat('#,##0').format(pay)),
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: context.roleColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Offline: how many check-ins wait on the phone (the engine's count), on
/// the orange tint (the Trucker · Offline and pause board).
class _OfflineCheckIns extends StatelessWidget {
  const _OfflineCheckIns({required this.unsent});

  final int unsent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const Key('trip_mode_offline'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.orangeTint,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.cloud_off, size: 22, color: AppTheme.orangeInk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.tripModeOfflineTitle,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.tripModeOfflineWaiting(unsent),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppTheme.orangeInk,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        Text(l10n.tripModeLoadFailed, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        TextButton(onPressed: onRetry, child: Text(l10n.retry)),
      ],
    );
  }
}
