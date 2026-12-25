import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_picker.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_uploader.dart';
import 'package:wereda_connect/features/crop_listing/domain/crop_photos.dart';
import 'package:wereda_connect/features/crop_listing/domain/models/crop_type.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_event.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_state.dart';
import 'package:wereda_connect/features/crop_listing/presentation/widgets/crop_form_parts.dart';
import 'package:wereda_connect/features/crop_listing/presentation/widgets/crop_photo_picker_field.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/core/utils/contact_in_text.dart';
import 'package:wereda_connect/core/utils/kg_entry.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/route_preview_card.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/navigation/pop_if_current.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/crop_glyph.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';
import 'package:wereda_connect/shared/widgets/labeled_field.dart';
import 'package:wereda_connect/shared/widgets/offline_banner.dart';
import 'package:wereda_connect/shared/widgets/place_selector.dart';
import 'package:wereda_connect/shared/widgets/voice_note_widget.dart';

/// Screen for creating a new crop listing (the Farmer · Create crop listing
/// board): the crop as three text tiles per row, the required 2 to 4 photos
/// (crop-listing-api.md 1.6.0), quantity and price side by side, the
/// location with the farm drawn from the GPS fix, the description and the
/// voice note, and Save pinned at the foot.
///
/// - Large touch targets (48dp min)
/// - Localized labels and validation
/// - BlocListener for state transitions
/// - Loading spinner on submit
class CreateCropListingScreen extends StatefulWidget {
  /// Injectable GPS capture service (for testing).
  final GpsCaptureService? gpsCaptureService;

  /// Injectable camera and gallery access (for testing).
  final CropPhotoPicker? photoPicker;

  /// Web: a location blocked for good names the browser's site settings
  /// and offers no settings button (FUP-447). For tests.
  final bool isWeb;

  const CreateCropListingScreen({
    this.gpsCaptureService,
    this.photoPicker,
    this.isWeb = kIsWeb,
    super.key,
  });

  @override
  State<CreateCropListingScreen> createState() =>
      _CreateCropListingScreenState();
}

class _CreateCropListingScreenState extends State<CreateCropListingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantityController = TextEditingController();
  final _priceController = TextEditingController();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();

  /// Pre-generated listing ID: names the voice note and the photos, and is
  /// the listing's id once saved.
  final String _listingId = const Uuid().v4();

  CropType? _selectedCropType;
  String? _audioNoteRef;

  /// The photos picked so far (2 to 4 to save).
  List<CropPhotoDraft> _photos = const [];

  /// The place chosen from the location selector, if any. Null for free text.
  Place? _selectedLocationPlace;

  /// Whether the place field shows. It closes once a place is picked from
  /// the list (the board's card then names it) and "Change" opens it again.
  bool _placeFieldOpen = true;

  /// The field was opened by "Change": it takes the focus as it appears.
  bool _placeFieldFocus = false;

  late final GpsCaptureService _gpsCaptureService;
  GpsCaptureResult? _gpsResult;
  bool _gpsCapturing = false;

  /// Guards against accidental double-tap submission.
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _gpsCaptureService = widget.gpsCaptureService ?? GpsCaptureService();
    _captureGps();
    // The location card draws the towns around the farm from the place list.
    PlaceRepository.instance.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    }).ignore();
    _locationController.addListener(_onLocationTyped);
    // F-3: the total under quantity and price follows what is typed.
    _quantityController.addListener(_onAmountTyped);
    _priceController.addListener(_onAmountTyped);
  }

  void _onLocationTyped() {
    if (mounted) setState(() {});
  }

  /// The place field is closed only while a place picked from the list
  /// stands in it.
  bool get _placeFieldShown =>
      _placeFieldOpen ||
      _selectedLocationPlace == null ||
      _locationController.text.trim().isEmpty;

  void _onAmountTyped() {
    if (mounted) setState(() {});
  }

  /// F-3: quantity is typed in kilograms and price in ETB per kg, so the
  /// form says what the whole listing sells for and the price per quintal,
  /// once both are numbers above zero. Null otherwise.
  String? _totalLine(AppLocalizations l10n) => cropFormTotalLine(
        _quantityController.text,
        _priceController.text,
        l10n,
      );

  Future<void> _captureGps() async {
    setState(() => _gpsCapturing = true);
    final result = await _gpsCaptureService.captureCurrentPosition();
    if (!mounted) return;
    setState(() {
      _gpsResult = result;
      _gpsCapturing = false;
    });
  }

  /// The app's page in the phone's settings, where a location permission
  /// denied for good is allowed again (FUP-447). Not on web.
  void _openLocationSettings() => _gpsCaptureService.openAppSettings().ignore();

  @override
  void dispose() {
    _locationController.removeListener(_onLocationTyped);
    _quantityController.removeListener(_onAmountTyped);
    _priceController.removeListener(_onAmountTyped);
    _quantityController.dispose();
    _priceController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _handleSave() {
    // Prevent accidental double-tap submission
    if (_isSubmitting) return;
    if (!_formKey.currentState!.validate()) return;

    final l10n = AppLocalizations.of(context)!;

    if (_selectedCropType == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.cropTypeRequired)),
      );
      return;
    }

    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.notAuthenticated)),
      );
      return;
    }

    // Prefer the device GPS fix; fall back to the picked place's centroid.
    // Never send 0,0: the server rejects it as CROP_VALIDATION.
    final latitude = _gpsResult?.latitude ?? _selectedLocationPlace?.lat;
    final longitude = _gpsResult?.longitude ?? _selectedLocationPlace?.lng;
    if (latitude == null || longitude == null) {
      // FUP-447: why there is no fix, as under the location.
      final cause = _gpsResult?.unavailableCause;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cropLocationCauseText(l10n, cause, isWeb: widget.isWeb) ??
                l10n.cropLocationCoordinatesRequired,
          ),
          action: cause == GpsUnavailableCause.deniedForever && !widget.isWeb
              ? SnackBarAction(
                  label: l10n.checkInOpenSettings,
                  onPressed: _openLocationSettings,
                )
              : null,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    context.read<CropListingBloc>().add(
          CreateCropListing(
            farmerId: authState.userId,
            farmerName: authState.userName,
            farmerPhone: authState.phoneNumber,
            cropType: _selectedCropType!.name,
            // Typed in kilograms; the listing is stored and sent in
            // quintals (crop-listing-api.md), converted here and nowhere
            // else.
            quantity: quintalsFromKg(parseKgEntry(_quantityController.text)!),
            pricePerKg: double.parse(_priceController.text),
            latitude: latitude,
            longitude: longitude,
            locationName: _locationController.text.trim(),
            description: _descriptionController.text.trim(),
            audioNoteRef: _audioNoteRef,
            woreda: authState.woreda,
            placeId: _selectedLocationPlace?.id,
            photos: _photos,
            listingId: _listingId,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return BlocListener<CropListingBloc, CropListingState>(
      listener: (context, state) {
        if (state is CropListingCreated) {
          _isSubmitting = false;
          // E-5: saved and sent, or saved on the phone to send later.
          showSavedOrSent(context, sent: l10n.listingSaved).ignore();
          popIfCurrent(context);
        } else if (state is CropListingError) {
          setState(() => _isSubmitting = false);
          if (state.message.contains('FRAUD_DUPLICATE_LISTING')) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.fraudDuplicateListing),
                backgroundColor: AppTheme.statusWarning,
              ),
            );
          } else if (state.message.contains(CropPhotoUploadException.marker)) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.cropPhotosUploadFailed),
                backgroundColor: AppTheme.statusError,
              ),
            );
          } else if (state.message.contains('FRAUD_VELOCITY_EXCEEDED')) {
            // Server buckets listing velocity by fixed UTC clock-hour, so the
            // limit resets at the next UTC hour boundary.
            final minutesToReset = 60 - DateTime.now().toUtc().minute;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.fraudVelocityExceeded(minutesToReset)),
                backgroundColor: AppTheme.statusWarning,
              ),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  localizeErrorCode(
                    state.code,
                    l10n,
                    message: state.message,
                  ),
                ),
                backgroundColor: AppTheme.statusError,
              ),
            );
          }
        }
      },
      child: Scaffold(
        // The board's header: the square Back beside the title, on the page.
        body: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            child: FwContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CropFormHeader(title: l10n.createListing),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Form(
                      key: _formKey,
                      child: _buildForm(context, l10n),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Save pinned at the foot over a hairline, as on the board. Driven by THIS screen's
        // own submission, not the shared bloc's CropListingLoading: the
        // still-mounted "My Crops" list re-dispatches LoadCropListings on
        // CropListingCreated, which would otherwise re-gray this button
        // around the pop.
        bottomNavigationBar: FwBottomActions(
          hairline: true,
          children: [
            FilledButton(
              onPressed: _isSubmitting ? null : _handleSave,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                textStyle: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontFamilyFallback: AppTheme.ethiopicFontFallback,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppTheme.ink,
                        ),
                      ),
                    )
                  : Text(l10n.save),
            ),
            // Web saves straight to the server, nothing waits in a browser.
            if (!kIsWeb) FwActionNote(l10n.savedOnPhoneFirstNote),
          ],
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Crop type selection
        CropFormSectionLabel(
          icon: Icons.eco_outlined,
          text: l10n.selectCropType,
        ),
        const SizedBox(height: 10),
        _CropTypeGrid(
          selectedCropType: _selectedCropType,
          onSelected: (type) {
            setState(() {
              _selectedCropType = type;
            });
          },
        ),
        const SizedBox(height: 18),

        // The required photos: buyers see them before they decide.
        CropPhotoPickerField(
          key: const Key('create_listing_photos'),
          photos: _photos,
          picker: widget.photoPicker,
          onChanged: (photos) => setState(() => _photos = photos),
        ),
        const SizedBox(height: 18),

        // Quantity and price side by side, labels above
        // (Farmer · Create crop listing board).
        LabeledFieldPair(
          first: KgQuantityField.labeled(
            controller: _quantityController,
            l10n: l10n,
            fieldKey: const Key('create_listing_quantity'),
          ),
          second: LabeledField(
            label: l10n.priceInBirr,
            field: TextFormField(
              key: const Key('create_listing_price'),
              controller: _priceController,
              decoration: labeledFieldDecoration(
                suffixText: l10n.etbPerKg,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  RegExp(r'^\d+\.?\d{0,2}'),
                ),
              ],
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return l10n.priceRequired;
                }
                final price = double.tryParse(value);
                if (price == null || price <= 0) {
                  return l10n.priceRequired;
                }
                return null;
              },
            ),
          ),
        ),
        if (_totalLine(l10n) case final total?) ...[
          const SizedBox(height: 6),
          Text(
            total,
            key: const Key('create_listing_total'),
            style: LabeledField.helperStyle,
          ),
        ],
        // BUG-26: a price that looks typed per quintal is questioned. Save
        // still works.
        if (isUnlikelyPricePerKg(double.tryParse(_priceController.text))) ...[
          const SizedBox(height: 6),
          Text(
            l10n.cropFormPriceHighWarning,
            key: const Key('create_listing_price_warning'),
            style: LabeledField.helperStyle.copyWith(
              color: AppTheme.statusWarning,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 18),

        // Location, as on the board: the raised card with the farm drawn
        // from the GPS fix (else the picked place), the GPS state and
        // "Change". The place field shows until a place is picked from the
        // list, and again after "Change".
        CropFormSectionLabel(
          icon: Icons.place_outlined,
          text: l10n.location,
        ),
        const SizedBox(height: 10),
        _LocationCard(
          gpsResult: _gpsResult,
          isCapturing: _gpsCapturing,
          place: _selectedLocationPlace,
          locationName: _locationController.text.trim(),
          onRetry: _captureGps,
          onOpenSettings: widget.isWeb ? null : _openLocationSettings,
          onChange: _placeFieldShown
              ? null
              : () => setState(() {
                    _placeFieldOpen = true;
                    _placeFieldFocus = true;
                  }),
          // A field no place was picked in is checked on Save, so it is
          // kept in the form: only a picked place closes it.
          placeField: _placeFieldShown
              ? Semantics(
                  // The suggestions stay their own nodes: the label is
                  // read on its own, just before the field.
                  label: l10n.location,
                  child: PlaceSelector(
                    key: const Key('create_listing_location'),
                    controller: _locationController,
                    labelAbove: true,
                    showSearchIcon: false,
                    hintText: l10n.wereda,
                    autofocus: _placeFieldFocus,
                    selectAllOnFocus: _placeFieldFocus,
                    onPlaceSelected: (place) => setState(() {
                      _selectedLocationPlace = place;
                      if (place != null) {
                        _placeFieldOpen = false;
                        _placeFieldFocus = false;
                      }
                    }),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return l10n.locationRequired;
                      }
                      // FUP-49: buyers read it before any order.
                      if (refusesContactInText(value)) {
                        return l10n.errorContactInText;
                      }
                      return null;
                    },
                  ),
                )
              : null,
        ),
        const SizedBox(height: 18),

        // Description input
        LabeledField(
          label: l10n.description,
          field: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                key: const Key('create_listing_description'),
                controller: _descriptionController,
                decoration: labeledFieldDecoration(),
                maxLines: 3,
                keyboardType: TextInputType.multiline,
                validator: (value) => refusesContactInText(value)
                    ? l10n.errorContactInText
                    : null,
              ),
              // WC-281: Lite has no escrow to wait for, and a number in the
              // text is allowed.
              if (!Environment.lite) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.detailNoPhoneNumbersNote,
                  style: LabeledField.helperStyle,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Audio voice note
        Builder(
          builder: (context) {
            final authState = context.read<AuthBloc>().state;
            final userId =
                authState is AuthAuthenticated ? authState.userId : '';
            return VoiceNoteWidget(
              audioFilePath: _audioNoteRef,
              userId: userId,
              entityId: _listingId,
              onRecorded: (path) {
                setState(() => _audioNoteRef = path);
              },
              onDeleted: () {
                setState(() => _audioNoteRef = null);
              },
            );
          },
        ),
      ],
    );
  }
}

/// Why the farm has no GPS fix and what to do (FUP-447): location off, not
/// allowed, or blocked for good (the app settings on the phone, the
/// browser's site settings on web), each with the wereda list as the way
/// round. Null for no signal (or no capture yet), where the board's hint
/// (and on Save [AppLocalizations.cropLocationCoordinatesRequired]) stays.
String? cropLocationCauseText(
  AppLocalizations l10n,
  GpsUnavailableCause? cause, {
  required bool isWeb,
}) =>
    switch (cause) {
      GpsUnavailableCause.locationOff => l10n.cropLocationOff,
      GpsUnavailableCause.permissionDenied => l10n.cropLocationNotAllowed,
      GpsUnavailableCause.deniedForever =>
        isWeb ? l10n.cropLocationBlockedWeb : l10n.cropLocationBlocked,
      GpsUnavailableCause.noSignal || null => null,
    };

/// The board's location card: raised, the farm on a small drawing with the
/// towns around it, and in the foot the GPS state (captured as a tint
/// pill, capturing, or unavailable with a retry) beside "Change", which
/// opens the place field again. [placeField] sits under the card while it
/// is open. Without any position yet it is the field and the GPS state
/// alone. Without a fix the hint under it says why (FUP-447), or to pick
/// the wereda from the list.
class _LocationCard extends StatelessWidget {
  final GpsCaptureResult? gpsResult;
  final bool isCapturing;
  final Place? place;
  final String locationName;
  final VoidCallback onRetry;

  /// Opens the app's page in the phone's settings for a location blocked
  /// for good; null on web, where the hint names the site settings.
  final VoidCallback? onOpenSettings;

  /// Opens the place field; null while the field is open.
  final VoidCallback? onChange;
  final Widget? placeField;

  const _LocationCard({
    required this.gpsResult,
    required this.isCapturing,
    required this.place,
    required this.locationName,
    required this.onRetry,
    required this.onOpenSettings,
    required this.onChange,
    required this.placeField,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final gps = gpsResult != null && gpsResult!.isAvailable ? gpsResult : null;
    final lat = gps?.latitude ?? place?.lat;
    final lng = gps?.longitude ?? place?.lng;
    final status = _GpsStatusIndicator(
      gpsResult: gpsResult,
      isCapturing: isCapturing,
      onRetry: onRetry,
      placeName: locationName.isNotEmpty
          ? locationName
          : place?.displayName(Localizations.localeOf(context).languageCode),
    );
    final cause = gpsResult?.unavailableCause;
    final settings = onOpenSettings;
    final hint = gps == null && !isCapturing
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cropLocationCauseText(
                        l10n,
                        cause,
                        isWeb: settings == null,
                      ) ??
                      l10n.detailGpsPickFromList,
                  key: const Key('create_listing_location_reason'),
                  style: LabeledField.helperStyle,
                ),
                if (cause == GpsUnavailableCause.deniedForever &&
                    settings != null)
                  TextButton.icon(
                    key: const Key('create_listing_location_settings'),
                    onPressed: settings,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                    ),
                    icon: const Icon(Icons.settings, size: 18),
                    label: Text(l10n.checkInOpenSettings),
                  ),
              ],
            ),
          )
        : null;
    final field = placeField;
    if (lat == null || lng == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (field != null) ...[field, const SizedBox(height: 8)],
          status,
          if (hint != null) hint,
        ],
      );
    }
    final change = onChange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlacePreviewCard(
          key: const Key('create_listing_location_card'),
          lat: lat,
          lng: lng,
          label: l10n.detailYourFarm,
          height: 116,
          places: PlaceRepository.instance.isLoaded
              ? PlaceRepository.instance.places
              : const [],
          excludeId: gps == null ? place?.id : null,
          footerPadding: change == null
              ? const EdgeInsets.fromLTRB(16, 12, 16, 14)
              : const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 6),
          // A wrap: with large text or a long place the link moves under
          // the pill instead of squeezing it.
          footer: change == null
              ? status
              : Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    status,
                    TextButton(
                      key: const Key('create_listing_location_change'),
                      onPressed: change,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontFamilyFallback: AppTheme.ethiopicFontFallback,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      child: Text(l10n.detailChange),
                    ),
                  ],
                ),
        ),
        if (field != null) ...[const SizedBox(height: 10), field],
        if (hint != null) hint,
      ],
    );
  }
}

/// GPS status: capturing, the board's green "GPS Captured · place" chip, or
/// "GPS unavailable" in cream with a retry.
class _GpsStatusIndicator extends StatelessWidget {
  final GpsCaptureResult? gpsResult;
  final bool isCapturing;
  final VoidCallback onRetry;
  final String? placeName;

  const _GpsStatusIndicator({
    required this.gpsResult,
    required this.isCapturing,
    required this.onRetry,
    this.placeName,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (isCapturing) {
      return Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(l10n.deliveryGpsCapturing, style: LabeledField.helperStyle),
        ],
      );
    }

    if (gpsResult != null && gpsResult!.isAvailable) {
      final name = placeName;
      return Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        child: FwPill(
          icon: Icons.check,
          label: name == null || name.isEmpty
              ? l10n.deliveryGpsCaptured
              : '${l10n.deliveryGpsCaptured} · $name',
          background: context.roleColors.tint,
          foreground: context.roleColors.primary,
        ),
      );
    }

    return Row(
      children: [
        FwPill(
          icon: Icons.warning_amber_rounded,
          label: l10n.deliveryGpsUnavailable,
          foreground: AppTheme.orangeInk,
        ),
        const SizedBox(width: 4),
        IconButton(
          onPressed: onRetry,
          tooltip: l10n.retry,
          visualDensity: VisualDensity.compact,
          icon: const Icon(
            Icons.refresh,
            size: 18,
            color: AppTheme.orangeInk,
          ),
        ),
      ],
    );
  }
}

/// The board's crop picker: three pills per row (44 tall), each with its
/// crop's glyph; the chosen one black with white ink and a check.
class _CropTypeGrid extends StatelessWidget {
  final CropType? selectedCropType;
  final ValueChanged<CropType> onSelected;

  const _CropTypeGrid({
    required this.selectedCropType,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final width = (constraints.maxWidth - 2 * gap) / 3;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: CropType.values.map((type) {
            final isSelected = selectedCropType == type;
            return Semantics(
              key: Key('create_listing_crop_${type.name}'),
              button: true,
              selected: isSelected,
              child: Material(
                color: isSelected ? AppTheme.ink : Colors.transparent,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: isSelected ? AppTheme.ink : AppTheme.fieldBorder,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelected(type),
                  child: Container(
                    width: width,
                    // 44 tall in a 48 tall row; taller with large text.
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (isSelected) ...[
                          const Icon(
                            Icons.check,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                        ],
                        CropGlyph(
                          cropKey: type.name,
                          size: 18,
                          color: isSelected ? Colors.white : AppTheme.inkSoft,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            type.displayName(l10n),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color:
                                  isSelected ? Colors.white : AppTheme.inkSoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
