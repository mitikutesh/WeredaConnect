import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/trip_capacity.dart';
import 'package:wereda_connect/core/models/trip_departure.dart';
import 'package:wereda_connect/core/utils/date_locale.dart';
import 'package:wereda_connect/core/utils/ethiopia_time.dart';
import 'package:wereda_connect/core/database/isar_service.dart'
    if (dart.library.html) 'package:wereda_connect/core/database/isar_service_web.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/buyer_intent.dart';
import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/order_pricing.dart';
import 'package:wereda_connect/core/models/order_status_sets.dart';
import 'package:wereda_connect/core/sync/listing_report_rules.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart'
    if (dart.library.html) 'package:wereda_connect/core/sync/sync_queue_web.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/buyer/domain/services/matching_service.dart'
    if (dart.library.html) 'package:wereda_connect/features/buyer/domain/services/matching_service_web.dart';
import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/core/utils/etb_format.dart';
import 'package:wereda_connect/core/utils/party_name.dart';
import 'package:wereda_connect/features/buyer/presentation/widgets/suggested_trip_card.dart';
import 'package:wereda_connect/features/contact/data/contact_reveal_repository.dart';
import 'package:wereda_connect/features/contact/presentation/listing_contact_actions.dart';
import 'package:wereda_connect/features/crop_listing/domain/models/crop_type.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_event.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/edit_crop_listing_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/widgets/crop_photo_views.dart';
import 'package:wereda_connect/features/listing_report/presentation/report_listing_sheet.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/screens/place_order_screen.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/features/reputation/domain/owner_reputation.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/route_preview_card.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_status_kind.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/navigation/pop_if_current.dart';
import 'package:wereda_connect/shared/services/place_normalizer.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/low_reputation_pill.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';
import 'package:wereda_connect/shared/widgets/offline_banner.dart';
import 'package:wereda_connect/features/order/presentation/commission_label.dart';

/// Full detail view for a single crop listing (the Buyer · Crop detail and
/// transport board): the crop and price large, the farmer, where it is (with
/// the buyer's place on the same drawing), the description, the suggested
/// transport with the price for the quantity needed, and the role's action
/// pinned at the foot (trucker → Create Delivery, buyer → Place Order;
/// contact opens on the order, ESC-48).
class CropListingDetailScreen extends StatefulWidget {
  final CropListing listing;
  final String currentUserId;
  final UserRole currentUserRole;
  final String? deliveryWoreda;
  final double? quantityNeeded;

  /// The buying request that led here, when opened from match results. When
  /// set, a [BuyerIntentBloc] must be provided above this screen; it is
  /// forwarded to [PlaceOrderScreen] so a covering order fulfills the request.
  final BuyerIntent? intent;

  /// B-2: the truck a buyer came from (Find crops on this route), chosen for
  /// transport when it can still take the order; otherwise the buyer is told
  /// why and picks from the suggested trucks as usual.
  final Trip? preselectedTrip;

  const CropListingDetailScreen({
    required this.listing,
    required this.currentUserId,
    required this.currentUserRole,
    this.deliveryWoreda,
    this.quantityNeeded,
    this.intent,
    this.preselectedTrip,
    super.key,
  });

  @override
  State<CropListingDetailScreen> createState() =>
      _CropListingDetailScreenState();
}

class _CropListingDetailScreenState extends State<CropListingDetailScreen> {
  /// The listing shown: the one opened, then the farmer's own edit of it as
  /// saved (SIM-56).
  late CropListing _listing = widget.listing;

  List<Trip>? _suggestedTrips;
  Trip? _selectedTrip;
  bool _tripsLoading = false;

  /// B-2: the truck the buyer came from, until its fresh copy is read with
  /// the suggested trucks ([_confirmPreselectedTrip]).
  Trip? _pendingTrip;

  /// Each suggested trucker's aggregate (`GET /ratings?rateeId=`), fetched
  /// once per screen (3G data); null when it cannot be read.
  final Map<String, Future<RatingSummary?>> _truckerRatings = {};

  Future<RatingSummary?> _truckerRatingFor(String truckerId) =>
      _truckerRatings.putIfAbsent(truckerId, () async {
        try {
          return await context
              .read<RatingBloc>()
              .repository
              .getRatingSummary(truckerId);
        } on Object {
          return null;
        }
      });

  @override
  void initState() {
    super.initState();
    // WC-281: a Lite request carries no transport, so no truck is chosen
    // or suggested here.
    if (!Environment.lite) _pickPreselectedTrip();
    if (!Environment.lite &&
        widget.currentUserRole == UserRole.buyer &&
        widget.deliveryWoreda != null) {
      _loadSuggestedTrips();
    }
    // The location drawing needs the place list for the buyer's place and
    // the towns on the way.
    PlaceRepository.instance.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    }).ignore();
    _watchNotSent();
  }

  @override
  void dispose() {
    _queueSub?.cancel();
    super.dispose();
  }

  /// BUG-36: the farmer's own listing has a create or an edit that has not
  /// reached the server yet. The status pill then says "Not sent yet" and a
  /// note says buyers do not see it, instead of looking like a synced
  /// listing. Never on web (no queue) nor for another role.
  bool _notSent = false;

  /// FUP-693: the farmer's own listing whose create was refused for good and
  /// that the phone kept. The pill says "Not accepted" (over "Not sent yet":
  /// nothing queued on it can land), a note says to delete it and post it
  /// again, and Edit is gone: Delete only takes it off the phone.
  bool _notAccepted = false;
  StreamSubscription<({int pending, int failed})>? _queueSub;

  bool get _isOwnListing =>
      widget.currentUserRole == UserRole.farmer &&
      _listing.farmerId == widget.currentUserId;

  /// Reads [_notSent] now and again whenever the phone's queue changes, so
  /// the mark goes once the listing was sent.
  void _watchNotSent() {
    if (!_isOwnListing) return;
    _loadNotSent();
    if (kIsWeb) return;
    try {
      _queueSub = context.read<SyncQueue>().watchCounts().listen(
            (_) => _loadNotSent(),
            onError: (Object _) {},
          );
    } on Object {
      // No queue above this screen (widget tests): read once.
    }
  }

  Future<void> _loadNotSent() async {
    if (!mounted) return;
    final CropListingBloc bloc;
    try {
      bloc = context.read<CropListingBloc>();
    } on Object {
      // No listing bloc above this screen: nothing is marked.
      return;
    }
    final waiting = await _changeWaiting(bloc);
    final refused = await _createRefused(bloc);
    if (mounted && (waiting != _notSent || refused != _notAccepted)) {
      setState(() {
        _notSent = waiting;
        _notAccepted = refused;
      });
    }
  }

  /// B-2: the truck the buyer came from, when it can still carry an order
  /// (open, its day not over, room left), waits for its fresh copy with the
  /// suggested trucks; else the buyer is told why once the screen shows and
  /// chooses from the suggested trucks.
  void _pickPreselectedTrip() {
    final trip = widget.preselectedTrip;
    if (trip == null ||
        widget.currentUserRole != UserRole.buyer ||
        widget.deliveryWoreda == null) {
      return;
    }
    final problem = tripBookingProblem(trip, now: DateTime.now());
    if (problem == null) {
      _pendingTrip = trip;
    } else {
      _tellTripProblem(problem);
    }
  }

  void _tellTripProblem(TripBookingProblem problem) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tripBookingProblemMessage(problem, AppLocalizations.of(context)!),
          ),
        ),
      );
    });
  }

  /// B-2: the truck the buyer came from as it is now, never the copy the
  /// trip detail held: its entry among [suggested], else read again by id
  /// (the cache the pull just refreshed, the server on web). Its price and
  /// room drive the transport line and Place Order. When it filled up,
  /// closed, left or is gone the buyer is told why and none is chosen.
  Future<Trip?> _confirmPreselectedTrip(List<Trip> suggested) async {
    final stale = _pendingTrip;
    if (stale == null) return null;
    _pendingTrip = null;
    Trip? fresh;
    for (final trip in suggested) {
      if (trip.tripId == stale.tripId) fresh = trip;
    }
    fresh ??= await _readTrip(stale.tripId);
    final problem = fresh == null
        ? TripBookingProblem.closed
        : tripBookingProblem(fresh, now: DateTime.now());
    if (problem != null) {
      _tellTripProblem(problem);
      return null;
    }
    return fresh;
  }

  Future<Trip?> _readTrip(String tripId) async {
    if (!mounted) return null;
    try {
      return await context
          .read<TripListingBloc>()
          .repository
          .getTripById(tripId);
    } on Object catch (e) {
      debugPrint('[CropListingDetail] trip re-read failed: $e');
      return null;
    }
  }

  Future<void> _loadSuggestedTrips() async {
    setState(() => _tripsLoading = true);

    // Mobile: refresh open trips from the server into Isar so the local read
    // below sees every trucker's trips even when this screen is opened
    // without a sibling event having pulled first. Null on web, where the web
    // matching stub fetches from the API directly. Offline failures fall back
    // to whatever is cached (offline-first).
    final marketplaceSync = _readMarketplaceSync();
    if (marketplaceSync != null) {
      try {
        await marketplaceSync.pullTrips();
      } on Object catch (e) {
        debugPrint('[CropListingDetail] trip pull failed, using cached: $e');
      }
    }

    List<Trip> trips;
    try {
      // On web, MatchingService is the web stub (accepts dynamic isar).
      // On mobile, IsarService.instance.db returns the real Isar instance.
      final matchingService = MatchingService(isar: IsarService.instance.db);
      trips = await matchingService.findTripsForListing(
        _listing,
        widget.deliveryWoreda!,
        widget.quantityNeeded ?? _listing.quantity,
      );
    } on Object catch (e) {
      // Suggested trips are secondary info, so degrade to an empty list rather
      // than failing the whole screen — but log it instead of swallowing
      // silently, so a real matching bug is not mistaken for "no trips".
      debugPrint('[CropListingDetail] suggested-trips matching failed: $e');
      trips = const [];
    }
    // B-2: the truck the buyer came from, fresh, first when matching left
    // it out (another spelling of the place), so the choice stays visible.
    final chosen = await _confirmPreselectedTrip(trips);
    if (!mounted) return;
    setState(() {
      _suggestedTrips =
          chosen == null || trips.any((t) => t.tripId == chosen.tripId)
              ? trips
              : [chosen, ...trips];
      if (chosen != null) _selectedTrip = chosen;
      _tripsLoading = false;
    });
  }

  /// Reads the (mobile-only) marketplace sync if it is provided. Returns null
  /// when absent (web, or a test that pumps this screen without providers) so
  /// the screen still works against cached data.
  MarketplaceSync? _readMarketplaceSync() {
    try {
      return context.read<MarketplaceSync?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// Open [PlaceOrderScreen], forwarding the buying request + its BLoC when
  /// this screen was reached from match results so a covering order marks the
  /// request fulfilled.
  Future<void> _openPlaceOrder({Trip? trip}) async {
    final farmerName = await _lookupFarmerName(_listing.farmerId);
    if (!mounted) return;
    final intent = widget.intent;
    final intentBloc = intent != null ? context.read<BuyerIntentBloc>() : null;
    final tripUnavailable = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) {
          final screen = PlaceOrderScreen(
            listing: _listing,
            farmerName: farmerName,
            selectedTrip: trip,
            intent: intent,
          );
          return intentBloc == null
              ? screen
              : BlocProvider.value(value: intentBloc, child: screen);
        },
      ),
    );
    // B-2: Place Order found the truck can no longer go (already told the
    // buyer why): unselect it and drop it from the suggestions.
    if (tripUnavailable == true && trip != null && mounted) {
      setState(() {
        if (_selectedTrip?.tripId == trip.tripId) _selectedTrip = null;
        _suggestedTrips =
            _suggestedTrips?.where((t) => t.tripId != trip.tripId).toList();
      });
    }
  }

  double get _quantity => widget.quantityNeeded ?? _listing.quantity;

  double get _cropCost => _quantity * 100 * _listing.pricePerKg;

  double get _transportCost =>
      _selectedTrip != null ? _quantity * _selectedTrip!.pricePerQuintal : 0.0;

  /// The server's formula: commission on the crop cost only (SIM-53). The
  /// rows show its santim-rounded legs (SIM-30), so they add up to the total.
  OrderPricing get _pricing =>
      OrderPricing(cropCost: _cropCost, transportCost: _transportCost);

  double get _commission => _pricing.commissionAmount;

  double get _total => _pricing.orderTotal;

  /// The buyer's place, resolved from the delivery wereda for the drawing.
  Place? get _buyerPlace {
    final name = widget.deliveryWoreda;
    if (name == null || name.trim().isEmpty) return null;
    if (!PlaceRepository.instance.isLoaded) return null;
    return PlaceRepository.instance.findByDisplayName(name.trim());
  }

  /// The crop's place: the listing's own position under its place name.
  Place? get _listingPlace {
    final listing = _listing;
    if (listing.location.latitude == 0 && listing.location.longitude == 0) {
      return null;
    }
    return Place(
      id: listing.placeId ?? 'listing-${listing.listingId}',
      en: listing.locationName,
      lat: listing.location.latitude,
      lng: listing.location.longitude,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cropType = CropType.fromKey(_listing.cropType);
    final isBuyer = widget.currentUserRole == UserRole.buyer;
    final lite = Environment.lite;
    final showTransport = !lite && isBuyer && widget.deliveryWoreda != null;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          child: FwContentWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Back and the status, then the crop large with the price.
                  Row(
                    children: [
                      const FwBackButton(),
                      const Spacer(),
                      if (_notAccepted)
                        FwPill(
                          key: const Key('listing_not_accepted_pill'),
                          label: l10n.listingNotAccepted,
                          icon: Icons.error_outline,
                          // The error tint, as the same mark on My Crops.
                          background: AppTheme.statusErrorContainer,
                          foreground: AppTheme.onStatusErrorContainer,
                        )
                      else if (_notSent)
                        FwPill(
                          key: const Key('listing_not_sent_pill'),
                          label: l10n.listingNotSentYet,
                          icon: Icons.cloud_upload_outlined,
                          // The orange tint, as the same mark on My Crops.
                          background: AppTheme.orangeTint,
                          foreground: AppTheme.orangeInk,
                        )
                      else
                        _StatusChip(status: _listing.status),
                    ],
                  ),
                  if (_notAccepted) ...[
                    const SizedBox(height: 12),
                    Text(
                      l10n.listingNotAcceptedNote,
                      key: const Key('listing_not_accepted_note'),
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.onStatusErrorContainer,
                      ),
                    ),
                  ] else if (_notSent) ...[
                    const SizedBox(height: 12),
                    Text(
                      l10n.listingNotSentYetNote,
                      key: const Key('listing_not_sent_note'),
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.orangeInk,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  // The photos first: the full 1024 px renditions, read
                  // when the detail opens (the list only has thumbs).
                  if (_listing.photos.isNotEmpty) ...[
                    CropPhotoGallery(listing: _listing),
                    const SizedBox(height: 16),
                  ],
                  _HeaderSection(cropType: cropType, listing: _listing),
                  const SizedBox(height: 16),

                  // Who sells it (Crop detail board): name and rating. Not
                  // for a listing without a real name (SIM-33).
                  if (partyDisplayName(_listing.farmerName, l10n)
                      .isNotEmpty) ...[
                    _FarmerCard(
                      listing: _listing,
                      showLowLabel: isBuyer,
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Where it is: the crop and the buyer on one drawing when
                  // both places are known, else the place name.
                  _LocationSection(
                    listing: _listing,
                    from: _listingPlace,
                    to: isBuyer ? _buyerPlace : null,
                    deliverTo: widget.deliveryWoreda,
                  ),

                  if (_listing.description.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _SectionLabel(
                      icon: Icons.notes_rounded,
                      text: l10n.description,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _listing.description,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: AppTheme.ink,
                      ),
                    ),
                  ],

                  // Suggested transport section (buyer with delivery woreda)
                  if (showTransport) ...[
                    const SizedBox(height: 16),
                    ..._buildTransportSection(context, l10n),
                  ],

                  if (isBuyer) ...[
                    const SizedBox(height: 16),
                    if (lite) ...[
                      // WC-281: a Lite buyer calls or messages the farmer
                      // straight from the listing (never on a listing of
                      // their own). Only on an active listing: the server
                      // refuses a first message and a reveal on any other.
                      if (_listing.farmerId != widget.currentUserId &&
                          _listing.status == ListingStatus.active)
                        ListingContactActions(
                          listingType: ContactRevealRepository.cropListing,
                          listingId: _listing.listingId,
                          ownerId: _listing.farmerId,
                          ownerName: _listing.farmerName,
                          buyerId: widget.currentUserId,
                        ),
                    ] else
                      // ESC-48: no contact before the money is held. The
                      // buyer reaches the farmer from the order once
                      // accepted.
                      Text(
                        l10n.contactAfterEscrowNote,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppTheme.slate,
                        ),
                      ),
                    // FUP-67: a buyer reports what no check can catch (a
                    // number in a voice note or a photo, a scam).
                    if (_listing.farmerId != widget.currentUserId) ...[
                      const SizedBox(height: 8),
                      ReportListingButton(
                        listingType: ReportedListingType.crop,
                        listingId: _listing.listingId,
                        reporterId: widget.currentUserId,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _bottomActions(context, l10n),
    );
  }

  List<Widget> _buildTransportSection(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    return [
      _SectionLabel(
        icon: Icons.local_shipping_outlined,
        text: l10n.suggestedTransport,
      ),
      const SizedBox(height: 10),

      // Trip cards or loading/empty state
      if (_tripsLoading)
        const Center(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          ),
        )
      else if (_suggestedTrips == null || _suggestedTrips!.isEmpty)
        FwCard(
          child: Center(
            child: Text(
              l10n.noTripsYet,
              style: const TextStyle(color: AppTheme.slate),
            ),
          ),
        )
      else
        ...(_suggestedTrips!.take(3).map(
              (trip) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                // The trucker's real rating ends the route line, as on the
                // board; nothing while it loads, offline or unrated.
                child: FutureBuilder<RatingSummary?>(
                  // ESC-31: a trip that carries the trucker's reputation
                  // copy shows it from the row and makes no call.
                  future: OwnerReputation.ofTrip(trip).isPresent
                      ? null
                      : _truckerRatingFor(trip.truckerId),
                  builder: (context, snapshot) {
                    final summary = snapshot.data;
                    final reputation = OwnerReputation.ofTrip(trip);
                    return SuggestedTripCard(
                      trip: trip,
                      isSelected: _selectedTrip?.tripId == trip.tripId,
                      rating: reputation.isPresent
                          ? reputation.rating
                          : (summary != null && summary.count > 0
                              ? summary.average
                              : null),
                      lowReputation: reputation.isLow,
                      onSelect: () {
                        setState(() {
                          _selectedTrip = _selectedTrip?.tripId == trip.tripId
                              ? null
                              : trip;
                        });
                      },
                    );
                  },
                ),
              ),
            )),

      // Price for the quantity the buyer needs (CropDetailM board): a flat
      // sand tile, the total in the role colour.
      const SizedBox(height: 6),
      FwCard.sand(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionLabel(
              icon: Icons.receipt_long_outlined,
              text: l10n.detailForQuantity(
                kgQuantityText(_quantity * kgPerQuintal, l10n),
              ),
              color: AppTheme.inkSoft,
            ),
            const SizedBox(height: 10),
            FwMoneyRow(
              label: l10n.cropCostLabel,
              amount: l10n.etbCurrency(formatEtbAmount(_pricing.cropCostEtb)),
            ),
            if (_selectedTrip != null) ...[
              const SizedBox(height: 8),
              FwMoneyRow(
                label: l10n.transportCostLabel,
                amount: l10n.etbCurrency(
                  formatEtbAmount(_pricing.transportCostEtb),
                ),
              ),
            ],
            const SizedBox(height: 8),
            FwMoneyRow(
              label: commissionLabelFor(l10n, _pricing.commissionRate),
              amount: l10n.etbCurrency(formatEtbAmount(_commission)),
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, thickness: 1, color: AppTheme.sketch),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.totalLabel,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  l10n.etbCurrency(formatEtbAmount(_total)),
                  key: const Key('crop_detail_total'),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: context.roleColors.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  /// SIM-56: the owner edits or deletes their own active listing.
  bool _deleting = false;

  /// SIM-56: the farmer's own active listing has Edit (how much is left, the
  /// price, the description) and Delete. A reserved, sold or expired listing
  /// has neither: its orders decide what happens to it. A listing whose
  /// create was refused for good (FUP-693) has Delete only, in any status.
  Widget? _ownerActions(AppLocalizations l10n) {
    // FUP-693: a refused create keeps Delete whatever its status on the
    // phone (one deleted offline before the refusal reads expired).
    if (_listing.farmerId != widget.currentUserId ||
        (_listing.status != ListingStatus.active && !_notAccepted)) {
      return null;
    }
    const label = TextStyle(
      fontFamily: AppTheme.fontFamily,
      fontFamilyFallback: AppTheme.ethiopicFontFallback,
      fontSize: 16,
      fontWeight: FontWeight.w800,
    );
    return FwBottomActions(
      children: [
        if (!_notAccepted) ...[
          FilledButton(
            key: const Key('crop_detail_edit'),
            onPressed: _deleting ? null : _openEdit,
            child: Text(l10n.edit),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(
          key: const Key('crop_detail_delete'),
          onPressed: _deleting ? null : _confirmDelete,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            // An outlined pill in the error colour: edge and label.
            foregroundColor: AppTheme.statusError,
            side: const BorderSide(color: AppTheme.statusError),
            textStyle:
                label.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          child: _deleting
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.delete),
        ),
      ],
    );
  }

  /// Opens the edit form on the bloc this screen uses, from the listing as
  /// it is now: read again first (the phone's copy may have taken the
  /// server's after a sync conflict while this screen showed an older one),
  /// and not at all while an earlier change still waits to go out. The saved
  /// listing replaces the one shown; when the listing changed since the form
  /// read it (an order took stock), nothing was saved: the listing is read
  /// again and the farmer told, so they edit what is there now.
  Future<void> _openEdit() async {
    final bloc = context.read<CropListingBloc>();
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    if (await _changeWaiting(bloc)) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.editListingWaiting)));
      return;
    }
    await _reloadListing(bloc);
    if (!mounted || _listing.status != ListingStatus.active) return;
    final result = await Navigator.push<EditListingResult>(
      context,
      MaterialPageRoute<EditListingResult>(
        builder: (_) => BlocProvider.value(
          value: bloc,
          child: EditCropListingScreen(
            listing: _listing,
            farmerId: widget.currentUserId,
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    final saved = result.saved;
    if (saved != null) {
      setState(() => _listing = saved);
      return;
    }
    if (result.changedElsewhere) {
      // Offline on web the new copy cannot be read: say so, rather than
      // that it changed while still showing the old one.
      final reread = await _reloadListing(bloc);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            reread
                ? (Environment.lite
                    ? l10n.liteEditListingChanged
                    : l10n.editListingChanged)
                : localizeErrorCode(AppErrorCode.network, l10n),
          ),
        ),
      );
    }
  }

  /// Whether an earlier change of this listing still waits to go out (the
  /// phone's queue; never on web). A read that fails lets the form open: the
  /// save checks again.
  Future<bool> _changeWaiting(CropListingBloc bloc) async {
    try {
      return await bloc.repository.hasChangeWaiting(_listing.listingId);
    } on Object catch (e) {
      debugPrint('[CropListingDetail] queue read failed: $e');
      return false;
    }
  }

  /// FUP-693: whether this listing's create was refused for good while the
  /// phone kept it (never on web). A read that fails reads no: the listing
  /// shows as before.
  Future<bool> _createRefused(CropListingBloc bloc) async {
    try {
      final refused =
          await bloc.repository.listingsWithCreateRefused([_listing.listingId]);
      return refused.contains(_listing.listingId);
    } on Object catch (e) {
      debugPrint('[CropListingDetail] refused create not read: $e');
      return false;
    }
  }

  /// The listing as it is now (the phone's copy, the server's on web). True
  /// when it was read; kept as shown when it cannot be (offline on web).
  Future<bool> _reloadListing(CropListingBloc bloc) async {
    try {
      final fresh = await bloc.repository.getListingById(_listing.listingId);
      if (fresh == null) return false;
      if (mounted) setState(() => _listing = fresh);
      return true;
    } on Object catch (e) {
      debugPrint('[CropListingDetail] listing re-read failed: $e');
      return false;
    }
  }

  /// Asks first, then refuses a listing that orders still need (as the
  /// server does, rule 10), then deletes it and goes back to My Crops. On
  /// the phone the delete is saved first and sent later; a refusal then puts
  /// the listing back (sync-protocol.md 1.17.0).
  Future<void> _confirmDelete() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.deleteListingTitle),
        content: Text(l10n.deleteListingBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('crop_detail_delete_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.statusError,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final bloc = context.read<CropListingBloc>();
    setState(() => _deleting = true);
    // WC-281: no money rides on a Lite request, so one never keeps a
    // listing from being removed (the server ends its open requests).
    final ordersInProgress =
        Environment.lite ? false : await _hasOrdersInProgress();
    if (!mounted) return;
    if (ordersInProgress != false) {
      setState(() => _deleting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ordersInProgress == true
                ? l10n.errorCropHasActiveOrders
                : l10n.deleteListingOrdersUnreadable,
          ),
        ),
      );
      return;
    }
    // This delete's own answer: the bloc is app-wide, so another screen's
    // list load must never be taken for it.
    final done = Completer<void>();
    bloc.add(
      DeleteCropListing(
        listingId: _listing.listingId,
        farmerId: widget.currentUserId,
        done: done,
      ),
    );
    try {
      await done.future;
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            localizeErrorCode(mapErrorToCode(e), l10n, message: '$e'),
          ),
          backgroundColor: AppTheme.statusError,
        ),
      );
      return;
    }
    if (!mounted) return;
    showSavedOrSent(context, sent: l10n.listingDeleted).ignore();
    popIfCurrent(context);
  }

  /// Whether an order this device knows still needs the listing
  /// ([listingRemovalBlockingOrderStatuses]): true or false, or null when
  /// the orders cannot be read (offline on web, no order repository). Null
  /// stops the delete: the server would refuse it too now (rule 10 in every
  /// environment), but the phone says why in plain words, and on the phone
  /// the refusal would only come back after the listing left My Crops.
  Future<bool?> _hasOrdersInProgress() async {
    try {
      final orders = await context
          .read<OrderBloc>()
          .repository
          .getOrdersByFarmer(widget.currentUserId);
      return orders.any(
        (order) =>
            order.listingId == _listing.listingId &&
            listingRemovalBlockingOrderStatuses.contains(order.status),
      );
    } on Object catch (e) {
      debugPrint('[CropListingDetail] order read before delete failed: $e');
      return null;
    }
  }

  /// The role's actions pinned at the foot: the buyer places the order
  /// (with the chosen transport, or without); the farmer edits or deletes
  /// their own active listing (SIM-56). A trucker has none: a delivery is
  /// created from its order, never from a listing (ESC-23).
  Widget? _bottomActions(BuildContext context, AppLocalizations l10n) {
    switch (widget.currentUserRole) {
      case UserRole.farmer:
        return _ownerActions(l10n);
      case UserRole.trucker:
        return null;
      case UserRole.buyer:
        if (Environment.lite) {
          // WC-281: one action, a request with no transport and no money.
          return FwBottomActions(
            children: [
              FilledButton(
                key: const Key('crop_detail_place_order'),
                onPressed: () => _openPlaceOrder(),
                child: Text(l10n.liteSendRequest),
              ),
            ],
          );
        }
        final withTransport =
            widget.deliveryWoreda != null && _selectedTrip != null;
        return FwBottomActions(
          children: [
            FilledButton(
              key: const Key('crop_detail_place_order'),
              onPressed: () => _openPlaceOrder(trip: _selectedTrip),
              child: Text(
                withTransport ? l10n.placeOrderWithTransport : l10n.placeOrder,
              ),
            ),
            if (withTransport) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('crop_detail_place_order_no_transport'),
                onPressed: () => _openPlaceOrder(),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  textStyle: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontFamilyFallback: AppTheme.ethiopicFontFallback,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(l10n.placeOrderNoTransport),
              ),
            ],
          ],
        );
    }
  }

  /// The farmer's name for the order: the listing's, else the cached
  /// profile's (phone only), else empty. Never the id (FUP-130): the server
  /// stamps the name it knows and the screens label an unnamed farmer.
  Future<String> _lookupFarmerName(String farmerId) async {
    final listed = partyNameToStore(_listing.farmerName);
    if (listed.isNotEmpty || kIsWeb) return listed;
    final isar = IsarService.instance.db;
    final farmer =
        await isar.users.filter().userIdEqualTo(farmerId).findFirst();
    return partyNameToStore(farmer?.name);
  }
}

/// A section's uppercase label with its small icon before it (CropDetailM
/// board: Description, Suggested Transport, For 1,500 kg).
class _SectionLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _SectionLabel({
    required this.icon,
    required this.text,
    this.color = AppTheme.slate,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text.toUpperCase(),
              style: FwText.sectionLabel.copyWith(color: color),
            ),
          ),
        ),
      ],
    );
  }
}

/// The crop large with how much is left (kilograms first, the quintals
/// after in parentheses) and when it was listed, and the price large in
/// the role colour on the right (CropDetailM board).
class _HeaderSection extends StatelessWidget {
  final CropType cropType;
  final CropListing listing;

  const _HeaderSection({required this.cropType, required this.listing});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final listed = l10n.myCropsListedOn(
      formatMonthDay(dayInEthiopia(listing.createdAt)),
    );
    final kg = listing.quantity * kgPerQuintal;
    final quintals = quintalsInParensText(kg, l10n);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  cropType.displayName(l10n),
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.3,
                    height: 1.05,
                    color: AppTheme.ink,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              // "2,800 kg left (28 quintals) · listed Mon".
              Text.rich(
                key: const Key('crop_detail_quantity_line'),
                TextSpan(
                  children: [
                    TextSpan(
                      text: l10n.marketKgLeft(kgQuantityText(kg, l10n)),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    TextSpan(
                      text: [
                        if (quintals.isNotEmpty) ' $quintals',
                        ' · $listed',
                      ].join(),
                    ),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.slate,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatEtbAmount(listing.pricePerKg),
              style: TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.3,
                height: 1.05,
                color: context.roleColors.primary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.etbPerKg,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppTheme.slate,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The listing's status as the board's small pill.
class _StatusChip extends StatelessWidget {
  final ListingStatus status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final (background, foreground, label) = switch (status) {
      ListingStatus.active => (
          context.roleColors.tint,
          context.roleColors.primary,
          l10n.listingStatusActive,
        ),
      ListingStatus.reserved => (
          AppTheme.orangeTint,
          AppTheme.orangeInk,
          l10n.listingStatusReserved,
        ),
      ListingStatus.draft => (
          AppTheme.sand,
          AppTheme.inkSoft,
          l10n.listingStatusDraft,
        ),
      ListingStatus.sold => (
          AppTheme.sand,
          AppTheme.inkSoft,
          l10n.listingStatusSold,
        ),
      ListingStatus.expired => (
          AppTheme.statusErrorContainer,
          AppTheme.onStatusErrorContainer,
          l10n.listingStatusExpired,
        ),
    };
    return FwPill(label: label, background: background, foreground: foreground);
  }
}

/// Where the crop is. With the buyer's place known too, the board's drawing
/// of both ends ("Meki · crop here", "Merkato · you") and the distance;
/// else the place name on a card.
class _LocationSection extends StatelessWidget {
  final CropListing listing;
  final Place? from;
  final Place? to;
  final String? deliverTo;

  const _LocationSection({
    required this.listing,
    required this.from,
    required this.to,
    required this.deliverTo,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final from = this.from;
    final to = this.to;
    final km = routeDistanceKm(from, to);
    // SIM-33: a junk place name ("105") is left out.
    final place = placeDisplayName(listing.locationName);
    if (from != null && to != null && km != null) {
      final languageCode = Localizations.localeOf(context).languageCode;
      return RoutePreviewCard(
        from: from,
        to: to,
        places: PlaceRepository.instance.places,
        fromLabel: place.isEmpty
            ? l10n.detailCropHere
            : '$place · ${l10n.detailCropHere}',
        toLabel: '${to.displayName(languageCode)} · '
            '${l10n.detailYou.toLowerCase()}',
        footer: l10n.detailKmToYou(km),
        height: 140,
      );
    }
    final deliverTo = this.deliverTo ?? '';
    if (place.isEmpty && deliverTo.isEmpty) return const SizedBox.shrink();
    return FwCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(
            Icons.location_on_outlined,
            size: 20,
            color: AppTheme.slate,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              place,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
          ),
          if (deliverTo.isNotEmpty)
            Text(
              '→ $deliverTo',
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.slate,
              ),
            ),
        ],
      ),
    );
  }
}

/// The farmer who sells the crop with their rating (average and count).
///
/// ESC-31: a listing that carries the server's reputation copy shows it
/// from the row, with no call and offline: the effective rating, how
/// reliably the farmer completes orders, when the copy was written and, for
/// a buyer ([showLowLabel]), the "Low reputation" label with one plain
/// line. A listing without the copy reads the aggregate best effort from
/// the server as before; "no ratings yet" while loading or offline.
class _FarmerCard extends StatefulWidget {
  final CropListing listing;

  /// Whether the "Low reputation" label is shown (buyers). The farmer
  /// looking at their own listing reads their standing on My reputation.
  final bool showLowLabel;

  const _FarmerCard({required this.listing, required this.showLowLabel});

  @override
  State<_FarmerCard> createState() => _FarmerCardState();
}

class _FarmerCardState extends State<_FarmerCard> {
  late final OwnerReputation _reputation =
      OwnerReputation.ofListing(widget.listing);

  // Fetched once, not on every rebuild (minimise 3G data usage), and not at
  // all when the row carries the copy.
  late final Future<RatingSummary>? _summaryFuture = _reputation.isPresent
      ? null
      : context
          .read<RatingBloc>()
          .repository
          .getRatingSummary(widget.listing.farmerId);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = partyDisplayName(widget.listing.farmerName, l10n).trim();
    final initials = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
    const muted = TextStyle(fontSize: 14, color: AppTheme.inkSoft);
    return FutureBuilder<RatingSummary>(
      future: _summaryFuture,
      builder: (context, snapshot) {
        final summary = snapshot.data;
        final double? average;
        final int count;
        if (_reputation.isPresent) {
          average = _reputation.rating;
          count = _reputation.count ?? 0;
        } else {
          final rated = summary != null && summary.count > 0;
          average = rated ? summary.average : null;
          count = rated ? summary.count : 0;
        }
        final reliability = _reputation.reliabilityPct;
        final asOf = _reputation.asOf;
        final low = widget.showLowLabel && _reputation.isLow;
        // CropDetailM board: a flat sand tile, the initials white on black.
        return FwCard.sand(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Padding(
            padding: EdgeInsets.zero,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppTheme.ink,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.15,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        average != null
                            ? '${l10n.farmerRating} '
                                '${average.toStringAsFixed(1)} · '
                                '${l10n.ratingsCount(count)}'
                            : '${l10n.farmerRating}: ${l10n.noRatingsYet}',
                        style: muted,
                      ),
                      if (_reputation.isPresent && reliability != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          Environment.lite
                              ? l10n.liteReputationReliability('$reliability')
                              : l10n.reputationReliability('$reliability'),
                          style: muted,
                        ),
                      ],
                      if (low) ...[
                        const SizedBox(height: 6),
                        const LowReputationPill(),
                        // "Paid orders" means nothing in Lite.
                        if (!Environment.lite) ...[
                          const SizedBox(height: 4),
                          Text(l10n.reputationLowInfo, style: muted),
                        ],
                      ],
                      if (_reputation.isPresent && asOf != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          l10n.reputationAsOf(
                            formatDate(dayInEthiopia(asOf)),
                          ),
                          style: muted,
                        ),
                      ],
                    ],
                  ),
                ),
                if (average != null) ...[
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        size: 16,
                        color: AppTheme.orange,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        average.toStringAsFixed(1),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.ink,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
