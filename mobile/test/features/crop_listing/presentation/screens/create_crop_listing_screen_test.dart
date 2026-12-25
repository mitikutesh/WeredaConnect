import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_picker.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_event.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_state.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/create_crop_listing_screen.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';
import 'package:wereda_connect/shared/widgets/place_selector.dart';
import 'package:wereda_connect/shared/widgets/crop_glyph.dart';
import '../../../../helpers/crop_photo_fixtures.dart';

class MockAuthBloc extends Mock implements AuthBloc {}

class MockCropListingBloc extends Mock implements CropListingBloc {}

class MockGpsCaptureService extends Mock implements GpsCaptureService {}

class MockConnectivityMonitor extends Mock implements ConnectivityMonitor {}

class FakeAuthEvent extends Fake implements AuthEvent {}

class FakeAuthState extends Fake implements AuthState {}

class FakeCropListingEvent extends Fake implements CropListingEvent {}

class FakeCropListingState extends Fake implements CropListingState {}

const _testTokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

void main() {
  late MockAuthBloc authBloc;
  late MockCropListingBloc cropListingBloc;
  late MockGpsCaptureService mockGpsService;

  setUpAll(() {
    registerFallbackValue(FakeAuthEvent());
    registerFallbackValue(FakeAuthState());
    registerFallbackValue(FakeCropListingEvent());
    registerFallbackValue(FakeCropListingState());
  });

  setUp(() {
    authBloc = MockAuthBloc();
    cropListingBloc = MockCropListingBloc();
    mockGpsService = MockGpsCaptureService();

    when(() => authBloc.state).thenReturn(
      const AuthAuthenticated(
        userId: 'farmer-001',
        tokens: _testTokens,
        role: UserRole.farmer,
      ),
    );
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => cropListingBloc.state).thenReturn(const CropListingInitial());
    when(() => cropListingBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
      (_) async => const GpsCaptureResult.success(
        latitude: 9.0,
        longitude: 38.7,
        accuracy: 10.0,
      ),
    );
  });

  Widget buildTestWidget({bool isWeb = false}) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<CropListingBloc>.value(value: cropListingBloc),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreateCropListingScreen(
          gpsCaptureService: mockGpsService,
          photoPicker: FakeCropPhotoPicker(),
          isWeb: isWeb,
        ),
      ),
    );
  }

  group('CreateCropListingScreen', () {
    // WC-281: Lite has no escrow to wait for before contact opens.
    testWidgets('Lite: no escrow note under the description', (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Description'), findsOneWidget);
      expect(find.textContaining('escrow'), findsNothing);
    });

    testWidgets('renders form fields', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Verify crop type grid is rendered
      expect(find.text('SELECT CROP TYPE'), findsOneWidget);

      // Verify form fields
      // Kilograms are typed (design canvas page M), never quintals.
      expect(find.text('Quantity (kg)'), findsOneWidget);
      expect(find.text('Quantity (quintals)'), findsNothing);
      expect(find.text('Price (ETB/kg)'), findsOneWidget);
      expect(find.text('LOCATION'), findsOneWidget);
      expect(find.text('Description'), findsOneWidget);

      // Verify save button and the offline save note under it
      expect(find.text('Save'), findsOneWidget);
      expect(
        find.text('Saved on your phone first, sent when you have network.'),
        findsOneWidget,
      );

      // Verify audio note placeholder
      expect(find.text('Record Audio Note'), findsOneWidget);
    });

    testWidgets('each crop pill draws its own glyph', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      for (final crop in ['teff', 'chickpea', 'coffee', 'sesame']) {
        final glyph = find.descendant(
          of: find.byKey(Key('create_listing_crop_$crop')),
          matching: find.byType(CropGlyph),
        );
        expect(glyph, findsOneWidget, reason: crop);
        expect(tester.widget<CropGlyph>(glyph).cropKey, crop);
      }
    });

    testWidgets('shows validation errors on empty submit', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Scroll to make Save button visible, then tap
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Should show validation errors (matching l10n strings)
      expect(find.text('Please enter the quantity'), findsOneWidget);
      expect(find.text('Price is required'), findsOneWidget);
      expect(find.text('Please enter the location'), findsOneWidget);
    });

    // F-3: quantity in kilograms, price per kg: the form says the total.
    testWidgets('shows the total and the price per quintal as typed',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      final total = find.byKey(const Key('create_listing_total'));
      expect(total, findsNothing);

      await tester.enterText(
        find.byKey(const Key('create_listing_quantity')),
        '1200',
      );
      await tester.pump();
      // A quantity alone is no total yet.
      expect(total, findsNothing);

      await tester.enterText(
        find.byKey(const Key('create_listing_price')),
        '42.5',
      );
      await tester.pump();
      // 1,200 kg (12 quintals) x 42.50 ETB/kg.
      expect(
        tester.widget<Text>(total).data,
        'Total: 51,000 ETB (4,250 ETB per quintal)',
      );

      await tester.enterText(
        find.byKey(const Key('create_listing_quantity')),
        '0',
      );
      await tester.pump();
      expect(total, findsNothing);
    });

    // BUG-26: 2,800 typed as a price per kg is a per-quintal price. From
    // 500 ETB per kg the form asks; it never blocks.
    testWidgets('questions a price per kg that looks typed per quintal',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      final warning = find.byKey(const Key('create_listing_price_warning'));
      final price = find.byKey(const Key('create_listing_price'));

      await tester.enterText(price, '28');
      await tester.pump();
      expect(warning, findsNothing);

      await tester.enterText(price, '499.99');
      await tester.pump();
      expect(warning, findsNothing);

      await tester.enterText(price, '500');
      await tester.pump();
      expect(warning, findsOneWidget);

      await tester.enterText(price, '2800');
      await tester.pump();
      expect(
        tester.widget<Text>(warning).data,
        'This price is for 1 kg and looks very high. If you typed the price '
        'of a quintal, divide it by 100.',
      );
      // A warning, not a validation error: the field itself stays valid.
      final field = tester.state<FormFieldState<String>>(price);
      expect(field.validate(), isTrue);
    });

    testWidgets('shows GPS captured indicator when GPS succeeds',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.textContaining('GPS Captured'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('shows GPS unavailable indicator when GPS fails',
        (tester) async {
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async =>
            const GpsCaptureResult.unavailable('Location services disabled'),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('GPS unavailable'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });
  });

  // CreateCropListingM: the raised location card with "Change".
  group('Location card', () {
    final card = find.byKey(const Key('create_listing_location_card'));
    final change = find.byKey(const Key('create_listing_location_change'));
    final field = find.byType(PlaceSelector);
    const meki = Place(id: 'gn-2', en: 'Meki', lat: 8.15, lng: 38.82);

    testWidgets('the card leads; the field stays until a place is picked',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(card, findsOneWidget);
      expect(field, findsOneWidget);
      expect(change, findsNothing);
      // The card is over the field, as on the board.
      expect(
        tester.getBottomLeft(card).dy,
        lessThanOrEqualTo(tester.getTopLeft(field).dy),
      );

      // Typed text that is not a pick keeps the field (it is checked on
      // Save).
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextFormField)),
        'Meki',
      );
      await tester.pump();
      expect(field, findsOneWidget);
      expect(change, findsNothing);
    });

    testWidgets('a picked place closes the field; Change opens it focused',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextFormField)),
        'Meki',
      );
      tester.widget<PlaceSelector>(field).onPlaceSelected!(meki);
      await tester.pumpAndSettle();

      expect(field, findsNothing);
      expect(find.text('GPS Captured · Meki'), findsOneWidget);
      expect(change, findsOneWidget);
      expect(tester.widget<TextButton>(change).child, isA<Text>());
      expect(find.text('Change'), findsOneWidget);
      // A real tap target.
      expect(tester.getSize(change).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(change).width, greaterThanOrEqualTo(48));

      await tester.ensureVisible(change);
      await tester.tap(change);
      await tester.pumpAndSettle();

      expect(field, findsOneWidget);
      expect(change, findsNothing);
      final input = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(input.focusNode.hasFocus, isTrue);
      expect(input.controller.text, 'Meki');
    });

    testWidgets('without any position there is no card, only the field',
        (tester) async {
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async =>
            const GpsCaptureResult.unavailable('Location services disabled'),
      );
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(card, findsNothing);
      expect(field, findsOneWidget);
      expect(change, findsNothing);
    });

    testWidgets('the picked place draws the card when GPS is unavailable',
        (tester) async {
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async =>
            const GpsCaptureResult.unavailable('Location services disabled'),
      );
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextFormField)),
        'Meki',
      );
      tester.widget<PlaceSelector>(field).onPlaceSelected!(meki);
      await tester.pumpAndSettle();

      expect(card, findsOneWidget);
      expect(field, findsNothing);
      expect(change, findsOneWidget);
    });

    testWidgets('Save sits over a hairline', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      final bar = tester.widget<FwBottomActions>(find.byType(FwBottomActions));
      expect(bar.hairline, isTrue);
    });
  });

  group('Fraud error handling', () {
    Widget buildFraudTestWidget(
      StreamController<CropListingState> controller,
    ) {
      // Override stream mock to use the given controller
      when(() => cropListingBloc.stream).thenAnswer((_) => controller.stream);

      return MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<CropListingBloc>.value(value: cropListingBloc),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CreateCropListingScreen(
            gpsCaptureService: mockGpsService,
            photoPicker: FakeCropPhotoPicker(),
          ),
        ),
      );
    }

    testWidgets(
        'shows duplicate listing snackbar on FRAUD_DUPLICATE_LISTING error',
        (tester) async {
      final controller = StreamController<CropListingState>.broadcast();
      addTearDown(controller.close);

      await tester.pumpWidget(buildFraudTestWidget(controller));
      await tester.pumpAndSettle();

      // Emit fraud duplicate listing error from BLoC
      controller.add(
        const CropListingError(
          message: 'FRAUD_DUPLICATE_LISTING: A similar listing already exists.',
        ),
      );
      await tester.pump();
      await tester.pump();

      // Verify the localized fraud message is shown in a snackbar
      expect(
        find.text(
          'A similar listing already exists. '
          'Please update your existing listing instead.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'shows velocity exceeded snackbar on FRAUD_VELOCITY_EXCEEDED error',
        (tester) async {
      final controller = StreamController<CropListingState>.broadcast();
      addTearDown(controller.close);

      await tester.pumpWidget(buildFraudTestWidget(controller));
      await tester.pumpAndSettle();

      // Emit fraud velocity exceeded error from BLoC
      controller.add(
        const CropListingError(
          message: 'FRAUD_VELOCITY_EXCEEDED: Too many listings.',
        ),
      );
      await tester.pump();
      await tester.pump();

      // Verify the localized fraud message is shown in a snackbar with a
      // minutes countdown. The exact count depends on the wall clock, so
      // match the pattern instead of a fixed value.
      expect(
        find.textContaining(
          RegExp(
            r'Too many listings created\. '
            r'You can try again in \d+ minutes?\.',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows generic error for non-fraud errors', (tester) async {
      final controller = StreamController<CropListingState>.broadcast();
      addTearDown(controller.close);

      await tester.pumpWidget(buildFraudTestWidget(controller));
      await tester.pumpAndSettle();

      // Emit a generic error from BLoC (unknown code → generic localized message)
      controller.add(
        const CropListingError(message: 'Something went wrong'),
      );
      await tester.pump();
      await tester.pump();

      // Verify the localized generic error is shown (not the raw exception text,
      // and not a fraud-specific message).
      expect(find.text('An error occurred'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });
  });

  group('Save button decoupled from shared bloc loading', () {
    Widget buildStreamWidget(StreamController<CropListingState> controller) {
      when(() => cropListingBloc.stream).thenAnswer((_) => controller.stream);
      return MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<CropListingBloc>.value(value: cropListingBloc),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CreateCropListingScreen(
            gpsCaptureService: mockGpsService,
            photoPicker: FakeCropPhotoPicker(),
          ),
        ),
      );
    }

    testWidgets(
        'stays enabled when the shared bloc emits CropListingLoading from '
        'a sibling screen (not this submit)', (tester) async {
      final controller = StreamController<CropListingState>.broadcast();
      addTearDown(controller.close);

      await tester.pumpWidget(buildStreamWidget(controller));
      await tester.pumpAndSettle();

      // The still-mounted "My Crops" list re-dispatches LoadCropListings after
      // a create, driving the SHARED bloc into loading. This screen's Save
      // button must NOT gray out — it tracks only its own submission.
      controller.add(const CropListingLoading());
      await tester.pump();

      final save = find.widgetWithText(FilledButton, 'Save');
      expect(save, findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    });
  });

  // E-5: a saved listing says whether it went out or waits on the phone.
  group('Saved or sent', () {
    for (final (online, message) in [
      (true, 'Listing saved successfully'),
      (false, 'Saved on your phone. It will be sent when you have network.'),
    ]) {
      testWidgets('${online ? 'online' : 'offline'}: "$message"',
          (tester) async {
        final controller = StreamController<CropListingState>.broadcast();
        addTearDown(controller.close);
        when(() => cropListingBloc.stream).thenAnswer((_) => controller.stream);
        final monitor = MockConnectivityMonitor();
        when(() => monitor.isConnected()).thenAnswer((_) async => online);
        await tester.pumpWidget(
          Provider<ConnectivityMonitor>.value(
            value: monitor,
            child: MultiBlocProvider(
              providers: [
                BlocProvider<AuthBloc>.value(value: authBloc),
                BlocProvider<CropListingBloc>.value(value: cropListingBloc),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CreateCropListingScreen(
                            gpsCaptureService: mockGpsService,
                            photoPicker: FakeCropPhotoPicker(),
                          ),
                        ),
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        controller.add(CropListingCreated(listing: CropListing()));
        await tester.pumpAndSettle();

        expect(find.byType(CreateCropListingScreen), findsNothing);
        expect(find.text(message), findsOneWidget);
      });
    }
  });

  group('Coordinates when GPS is unavailable (SIM-43)', () {
    setUp(() {
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async =>
            const GpsCaptureResult.unavailable('Location services disabled'),
      );
    });

    Future<void> fillForm(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('create_listing_crop_teff')));
      await addTestPhotos(tester);
      await tester.enterText(
        find.byKey(const Key('create_listing_quantity')),
        '10',
      );
      await tester.enterText(
        find.byKey(const Key('create_listing_price')),
        '50',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('create_listing_location')),
          matching: find.byType(TextFormField),
        ),
        'Bishoftu',
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapSave(WidgetTester tester) async {
      // The place suggestions hang below the location field, over the
      // pinned Save; a picker closes them, so close them here too.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
    }

    testWidgets('uses the picked place centroid instead of 0,0',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fillForm(tester);

      tester.widget<PlaceSelector>(find.byType(PlaceSelector)).onPlaceSelected!(
        const Place(id: 'gn-1', en: 'Bishoftu', lat: 8.75, lng: 38.98),
      );
      await tester.pump();
      await tapSave(tester);

      final event = verify(() => cropListingBloc.add(captureAny()))
          .captured
          .single as CreateCropListing;
      expect(event.latitude, 8.75);
      expect(event.longitude, 38.98);
      expect(event.placeId, 'gn-1');
    });

    Finder inSnackBar(String text) =>
        find.descendant(of: find.byType(SnackBar), matching: find.text(text));

    testWidgets('blocks save with a clear message when no coordinates',
        (tester) async {
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.unavailable(
          GpsCaptureResult.noSignalReason,
        ),
      );
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fillForm(tester);
      await tapSave(tester);

      verifyNever(() => cropListingBloc.add(any()));
      expect(
        inSnackBar(
          'GPS is unavailable. Pick your location from the list or turn on '
          'GPS.',
        ),
        findsOneWidget,
      );
    });

    // FUP-447: Save without a position says why there is no fix, with Open
    // settings on the phone for a location blocked for good.
    testWidgets('location off: Save says to turn it on', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fillForm(tester);
      await tapSave(tester);

      verifyNever(() => cropListingBloc.add(any()));
      expect(inSnackBar(l10n.cropLocationOff), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets('blocked for good: Save offers the app settings',
        (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.unavailable(
          GpsCaptureResult.permanentlyDeniedReason,
        ),
      );
      when(() => mockGpsService.openAppSettings())
          .thenAnswer((_) async => true);
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fillForm(tester);
      await tapSave(tester);

      expect(inSnackBar(l10n.cropLocationBlocked), findsOneWidget);
      // The snackbar slides in first.
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(
        find.widgetWithText(SnackBarAction, l10n.checkInOpenSettings),
      );
      await tester.pump();
      verify(() => mockGpsService.openAppSettings()).called(1);
    });

    testWidgets('blocked on web: Save names the site settings, no action',
        (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.unavailable(
          GpsCaptureResult.permanentlyDeniedReason,
        ),
      );
      await tester.pumpWidget(buildTestWidget(isWeb: true));
      await tester.pumpAndSettle();
      await fillForm(tester);
      await tapSave(tester);

      expect(inSnackBar(l10n.cropLocationBlockedWeb), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
    });
  });

  // FUP-447 (SPK-01 1.5): under the location, why there is no fix and what
  // to do, instead of "GPS unavailable" alone.
  group('Location without a fix says why (FUP-447)', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    const reasonKey = Key('create_listing_location_reason');
    const settingsKey = Key('create_listing_location_settings');

    void noFix(String reason) =>
        when(() => mockGpsService.captureCurrentPosition())
            .thenAnswer((_) async => GpsCaptureResult.unavailable(reason));

    final phone = {
      GpsCaptureResult.locationOffReason: l10n.cropLocationOff,
      GpsCaptureResult.permissionDeniedReason: l10n.cropLocationNotAllowed,
      GpsCaptureResult.permanentlyDeniedReason: l10n.cropLocationBlocked,
      GpsCaptureResult.noSignalReason: l10n.detailGpsPickFromList,
    };

    for (final MapEntry(key: reason, value: text) in phone.entries) {
      testWidgets('$reason: names the cause and the way out', (tester) async {
        noFix(reason);
        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(find.text('GPS unavailable'), findsOneWidget);
        expect(tester.widget<Text>(find.byKey(reasonKey)).data, text);
        expect(find.byIcon(Icons.refresh), findsOneWidget);
        expect(
          find.byKey(settingsKey),
          reason == GpsCaptureResult.permanentlyDeniedReason
              ? findsOneWidget
              : findsNothing,
          reason: 'only a permission denied for good needs the settings',
        );
      });
    }

    testWidgets('Open settings opens the app settings, then retry',
        (tester) async {
      noFix(GpsCaptureResult.permanentlyDeniedReason);
      when(() => mockGpsService.openAppSettings())
          .thenAnswer((_) async => true);
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(settingsKey));
      await tester.tap(find.byKey(settingsKey));
      await tester.pump();
      verify(() => mockGpsService.openAppSettings()).called(1);

      when(() => mockGpsService.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.success(
          latitude: 9.0,
          longitude: 38.7,
          accuracy: 10.0,
        ),
      );
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();

      expect(find.byKey(reasonKey), findsNothing);
      expect(find.byKey(settingsKey), findsNothing);
      expect(find.textContaining('GPS Captured'), findsOneWidget);
    });

    testWidgets('on web, blocked names the site settings, no button',
        (tester) async {
      noFix(GpsCaptureResult.permanentlyDeniedReason);
      await tester.pumpWidget(buildTestWidget(isWeb: true));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(reasonKey)).data,
        l10n.cropLocationBlockedWeb,
      );
      expect(find.byKey(settingsKey), findsNothing);
    });

    test('every cause has its text in am and om', () {
      for (final code in ['am', 'om']) {
        final other = lookupAppLocalizations(Locale(code));
        for (final cause in GpsUnavailableCause.values) {
          for (final isWeb in [false, true]) {
            final text = cropLocationCauseText(other, cause, isWeb: isWeb);
            if (cause == GpsUnavailableCause.noSignal) {
              expect(text, isNull);
            } else {
              expect(text, isNotEmpty);
              expect(
                text,
                isNot(cropLocationCauseText(l10n, cause, isWeb: isWeb)),
                reason: '$code $cause is translated',
              );
            }
          }
        }
      }
    });
  });

  group('Photos (crop-listing-api.md 1.6.0)', () {
    Widget buildWith(
      FakeCropPhotoPicker picker, {
      Stream<CropListingState>? states,
    }) {
      if (states != null) {
        when(() => cropListingBloc.stream).thenAnswer((_) => states);
      }
      return MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<CropListingBloc>.value(value: cropListingBloc),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CreateCropListingScreen(
            gpsCaptureService: mockGpsService,
            photoPicker: picker,
          ),
        ),
      );
    }

    Future<void> fillRest(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('create_listing_crop_teff')));
      await tester.enterText(
        find.byKey(const Key('create_listing_quantity')),
        '10',
      );
      await tester.enterText(
        find.byKey(const Key('create_listing_price')),
        '50',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('create_listing_location')),
          matching: find.byType(TextFormField),
        ),
        'Bishoftu',
      );
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
    }

    Future<void> tapSave(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
    }

    testWidgets('shows the required section with both sources', (tester) async {
      await tester.pumpWidget(buildWith(FakeCropPhotoPicker()));
      await tester.pumpAndSettle();

      expect(find.text('Photos of your crop'), findsOneWidget);
      expect(find.text('0 of 4'), findsOneWidget);
      expect(find.text('Take photo'), findsOneWidget);
      expect(find.text('From gallery'), findsOneWidget);
    });

    testWidgets('refuses to save without photos', (tester) async {
      await tester.pumpWidget(buildWith(FakeCropPhotoPicker()));
      await tester.pumpAndSettle();
      await fillRest(tester);
      await tapSave(tester);
      await tester.pumpAndSettle();

      verifyNever(() => cropListingBloc.add(any()));
      expect(find.text('Add at least 2 photos of your crop.'), findsOneWidget);
    });

    testWidgets('one photo is not enough; the error goes at the second',
        (tester) async {
      await tester.pumpWidget(buildWith(FakeCropPhotoPicker()));
      await tester.pumpAndSettle();
      await fillRest(tester);
      await addTestPhotos(tester, 1);
      await tapSave(tester);
      await tester.pumpAndSettle();

      verifyNever(() => cropListingBloc.add(any()));
      expect(find.text('Add at least 2 photos of your crop.'), findsOneWidget);

      await addTestPhotos(tester, 1);
      expect(find.text('Add at least 2 photos of your crop.'), findsNothing);
      expect(find.text('2 of 4'), findsOneWidget);
    });

    testWidgets('sends the photos and the form\'s listing id', (tester) async {
      await tester.pumpWidget(buildWith(FakeCropPhotoPicker()));
      await tester.pumpAndSettle();
      await fillRest(tester);
      await addTestPhotos(tester, 3);
      await tapSave(tester);

      final event = verify(() => cropListingBloc.add(captureAny()))
          .captured
          .single as CreateCropListing;
      expect(event.photos, hasLength(3));
      expect(event.photos.map((p) => p.photoId).toSet(), hasLength(3));
      expect(event.listingId, isNotNull);
    });

    testWidgets('tags the cover and removes a photo', (tester) async {
      await tester.pumpWidget(buildWith(FakeCropPhotoPicker()));
      await tester.pumpAndSettle();
      await addTestPhotos(tester);

      expect(find.text('Cover'), findsOneWidget);
      expect(find.byKey(const Key('create_listing_photo_1')), findsOneWidget);

      final remove = find.byTooltip('Remove photo').last;
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('create_listing_photo_1')), findsNothing);
      expect(find.text('1 of 4'), findsOneWidget);
    });

    testWidgets('the gallery asks only for the free slots and stops at 4',
        (tester) async {
      final picker = FakeCropPhotoPicker(galleryCount: 4);
      await tester.pumpWidget(buildWith(picker));
      await tester.pumpAndSettle();
      await addTestPhotos(tester, 1);

      final gallery = find.byKey(const Key('create_listing_photo_gallery'));
      await tester.ensureVisible(gallery);
      await tester.pumpAndSettle();
      await tester.tap(gallery);
      await tester.pumpAndSettle();

      expect(picker.galleryLimits, [3]);
      expect(find.text('4 of 4'), findsOneWidget);
      // Full: both sources are off.
      final camera = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('create_listing_photo_camera')),
      );
      expect(camera.onPressed, isNull);
    });

    testWidgets('explains a file that is not a usable photo', (tester) async {
      await tester.pumpWidget(
        buildWith(FakeCropPhotoPicker(issue: CropPhotoPickIssue.unsupported)),
      );
      await tester.pumpAndSettle();
      await addTestPhotos(tester, 1);

      expect(
        find.text(
          'That file is not a photo we can use. Choose a JPEG, PNG or WebP '
          'photo.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failed web photo upload has its own message',
        (tester) async {
      final controller = StreamController<CropListingState>.broadcast();
      addTearDown(controller.close);
      await tester.pumpWidget(
        buildWith(FakeCropPhotoPicker(), states: controller.stream),
      );
      await tester.pumpAndSettle();

      controller.add(
        const CropListingError(
          message: 'CROP_PHOTO_UPLOAD_FAILED: 1 of 2 photos did not upload',
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.text(
          'The photos did not upload. Check your connection and save again.',
        ),
        findsOneWidget,
      );
    });
  });

  // Design canvas page M: the farmer types kilograms; the listing is still
  // stored and sent in quintals (crop-listing-api.md), converted at the
  // form and nowhere else.
  group('Quantity in kilograms', () {
    Future<void> fill(WidgetTester tester, String kg) async {
      await tester.tap(find.byKey(const Key('create_listing_crop_teff')));
      await addTestPhotos(tester);
      await tester.enterText(
        find.byKey(const Key('create_listing_quantity')),
        kg,
      );
      await tester.enterText(
        find.byKey(const Key('create_listing_price')),
        '42',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('create_listing_location')),
          matching: find.byType(TextFormField),
        ),
        'Bishoftu',
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapSave(WidgetTester tester) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
    }

    testWidgets('4,000 kg typed is sent as 40 quintals', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fill(tester, '4000');

      // The unit, with the same amount in quintals beside it.
      expect(
        tester
            .widget<Text>(find.byKey(const Key('listing_quantity_unit')))
            .textSpan!
            .toPlainText(),
        'kg (40 q)',
      );
      await tapSave(tester);

      final event = verify(() => cropListingBloc.add(captureAny()))
          .captured
          .single as CreateCropListing;
      expect(event.quantity, 40);
      // The price stays per kg.
      expect(event.pricePerKg, 42);
    });

    testWidgets('a part of a quintal keeps its decimals', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fill(tester, '1234.56');
      await tapSave(tester);

      final event = verify(() => cropListingBloc.add(captureAny()))
          .captured
          .single as CreateCropListing;
      expect(event.quantity, 12.3456);
    });

    testWidgets('under 1 kg (0.01 quintals, the server\'s least) is refused',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fill(tester, '0.5');
      await tapSave(tester);
      await tester.pumpAndSettle();

      verifyNever(() => cropListingBloc.add(any()));
      expect(find.text('Enter at least 1 kg.'), findsOneWidget);
    });

    testWidgets('the field takes no more than 1,000,000.00 kg', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await fill(tester, '1000000.01');
      await tapSave(tester);
      await tester.pumpAndSettle();

      verifyNever(() => cropListingBloc.add(any()));
      expect(find.text('Enter at most 1,000,000 kg.'), findsOneWidget);
    });
  });
}
