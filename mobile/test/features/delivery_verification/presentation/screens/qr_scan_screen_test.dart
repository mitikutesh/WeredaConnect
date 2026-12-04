import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/security/local_auth_gate.dart';
import 'package:wereda_connect/features/delivery_verification/data/delivery_constants.dart';
import 'package:wereda_connect/features/delivery_verification/data/delivery_validation_exception.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/dropoff_handoff_store.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/handoff_code.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/photo_manager.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/qr_verification_service.dart';
import 'package:wereda_connect/features/delivery_verification/data/verification_type.dart';
import 'package:wereda_connect/features/delivery_verification/domain/repositories/base_delivery_repository.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_event.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_state.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/delivery_error_l10n.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/screens/qr_scan_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class MockDeliveryBloc extends Mock implements DeliveryBloc {}

class MockQrService extends Mock implements QrVerificationService {}

class MockGpsService extends Mock implements GpsCaptureService {}

class MockPhotoManager extends Mock implements PhotoManager {}

class MockDeliveryRepository extends Mock implements BaseDeliveryRepository {}

class FakeDeliveryEvent extends Fake implements DeliveryEvent {}

class FakeDelivery extends Fake implements Delivery {}

class FakeGate implements LocalAuthGate {
  LocalAuthOutcome outcome = LocalAuthOutcome.authenticated;
  int prompts = 0;

  @override
  Future<LocalAuthOutcome> authenticate(String reason) async {
    prompts++;
    return outcome;
  }

  @override
  Future<bool> isAvailable() async => true;
}

Delivery _delivery() => Delivery()
  ..deliveryId = 'delivery-001-abcd-efgh'
  ..tripId = 'trip-001'
  ..listingId = 'listing-001'
  ..farmerId = 'farmer-001'
  ..farmerName = 'Abebe Kebede'
  ..truckerId = 'trucker-001'
  ..truckerName = 'Tadesse Worku'
  ..buyerId = 'buyer-001'
  ..buyerName = 'Mekonnen Tadesse'
  ..qrToken = 'test-token'
  ..status = DeliveryStatus.pickedUp
  ..createdAt = DateTime(2026, 2, 20)
  ..updatedAt = DateTime(2026, 2, 20)
  ..version = 1;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDeliveryBloc bloc;
  late MockQrService qr;
  late MockGpsService gps;
  late FakeGate gate;
  late MemoryDropoffHandoffStore handoffs;
  late MockDeliveryRepository repository;
  late StreamController<DeliveryState> states;
  final delivery = _delivery();
  final l10n = lookupAppLocalizations(const Locale('en'));
  final typedCode =
      HandoffCode.derive(nonce: 'nonce-1', deliveryId: delivery.deliveryId);

  setUpAll(() {
    registerFallbackValue(FakeDeliveryEvent());
    registerFallbackValue(FakeDelivery());
    // The camera plugin is not present in widget tests.
    for (final name in [
      'dev.steenbakker.mobile_scanner/scanner/method',
      'dev.steenbakker.mobile_scanner/scanner/event',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });

  setUp(() {
    bloc = MockDeliveryBloc();
    states = StreamController<DeliveryState>.broadcast();
    when(() => bloc.state).thenReturn(const DeliveryInitial());
    when(() => bloc.stream).thenAnswer((_) => states.stream);
    handoffs = MemoryDropoffHandoffStore();
    repository = MockDeliveryRepository();
    when(() => bloc.repository).thenReturn(repository);
    when(
      () => repository.persistDropoffQrNonce(
        deliveryId: any(named: 'deliveryId'),
        nonce: any(named: 'nonce'),
        truckerId: any(named: 'truckerId'),
        renew: any(named: 'renew'),
      ),
    ).thenAnswer((_) async => DropoffCodeRegistration.sent);
    qr = MockQrService();
    when(() => qr.generateQrToken(any(), dropoff: true))
        .thenAnswer((_) async => ('drop-token', 'd.trucker-nonce'));
    when(() => qr.parseQrToken(any(), any())).thenReturn(
      const QrParseResult.valid(
        deliveryId: 'delivery-001-abcd-efgh',
        tripId: 'trip-001',
        farmerId: 'farmer-001',
        timestamp: 1,
        nonce: 'nonce-1',
      ),
    );
    gps = MockGpsService();
    when(() => gps.captureCurrentPosition()).thenAnswer(
      (_) async => const GpsCaptureResult.unavailable('test'),
    );
    gate = FakeGate();
  });

  tearDown(() => states.close());

  /// [pushed]: opened over a page, as the app does, so the screen can pop
  /// and a snackbar has a page to show on.
  Future<void> pumpScreen(
    WidgetTester tester,
    VerificationType type, {
    bool pushed = false,
    PhotoManager? photoManager,
    Delivery? subject,
  }) async {
    final screen = QrScanScreen(
      delivery: subject ?? delivery,
      verificationType: type,
      qrService: qr,
      gpsService: gps,
      photoManager: photoManager ?? MockPhotoManager(),
      localAuthGate: gate,
      handoffStore: handoffs,
    );
    await tester.pumpWidget(
      BlocProvider<DeliveryBloc>.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: pushed
              ? Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => screen),
                      ),
                      child: const Text('open'),
                    ),
                  ),
                )
              : screen,
        ),
      ),
    );
    if (pushed) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }
    await tester.pump();
  }

  Future<void> scanValidCode(
    WidgetTester tester,
    VerificationType type, {
    PhotoManager? photoManager,
    Delivery? subject,
  }) async {
    await pumpScreen(
      tester,
      type,
      photoManager: photoManager,
      subject: subject,
    );
    tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
      const BarcodeCapture(barcodes: [Barcode(rawValue: 'qr-token')]),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapConfirm(WidgetTester tester, String label) async {
    final button = find.widgetWithText(FilledButton, label);
    await tester.ensureVisible(button);
    await tester.tap(button);
    // Not pumpAndSettle: the button spins until the bloc answers.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a failed device auth blocks the delivery confirm',
      (tester) async {
    gate.outcome = LocalAuthOutcome.failed;
    await scanValidCode(tester, VerificationType.delivery);

    await tapConfirm(tester, 'Confirm Delivery');

    expect(gate.prompts, 1);
    verifyNever(() => bloc.add(any()));
    expect(
      find.byType(SnackBar),
      findsOneWidget,
      reason: 'the user is told why nothing happened',
    );
  });

  testWidgets('a passed device auth sends the delivery confirm',
      (tester) async {
    await scanValidCode(tester, VerificationType.delivery);

    await tapConfirm(tester, 'Confirm Delivery');

    expect(gate.prompts, 1);
    verify(() => bloc.add(any(that: isA<ConfirmDelivery>()))).called(1);
  });

  testWidgets('pickup scanning is not gated by device auth', (tester) async {
    gate.outcome = LocalAuthOutcome.failed;
    await scanValidCode(tester, VerificationType.pickup);

    await tapConfirm(tester, 'Confirm Pickup');

    expect(gate.prompts, 0);
    verify(() => bloc.add(any(that: isA<ConfirmPickup>()))).called(1);
  });

  // FRD-12: the photo taken at the handoff rides on the confirm (the phone's
  // file, which the sync queue uploads; on web the key of the photo that
  // went up already).
  testWidgets('the handoff photo goes with the pickup confirm', (tester) async {
    const path =
        '/data/user/0/app/files/photos/delivery-001-abcd-efgh/pickup-1.webp';
    final photos = MockPhotoManager();
    when(
      () => photos.captureAndCompress(
        deliveryId: any(named: 'deliveryId'),
        type: PhotoType.pickup,
      ),
    ).thenAnswer(
      (_) async =>
          const PhotoResult.success(localPath: path, fileSizeBytes: 90000),
    );
    await scanValidCode(tester, VerificationType.pickup, photoManager: photos);

    final addPhoto = find.text('Add Photo');
    await tester.ensureVisible(addPhoto);
    await tester.tap(addPhoto);
    await tester.pumpAndSettle();
    await tapConfirm(tester, 'Confirm Pickup');

    final event = verify(() => bloc.add(captureAny())).captured.single;
    expect((event as ConfirmPickup).photoRef, path);
  });

  testWidgets('a photo that failed says so and the confirm goes without it',
      (tester) async {
    final photos = MockPhotoManager();
    when(
      () => photos.captureAndCompress(
        deliveryId: any(named: 'deliveryId'),
        type: PhotoType.pickup,
      ),
    ).thenAnswer((_) async => const PhotoResult.error('Photo too large'));
    await scanValidCode(tester, VerificationType.pickup, photoManager: photos);

    final addPhoto = find.text('Add Photo');
    await tester.ensureVisible(addPhoto);
    await tester.tap(addPhoto);
    await tester.pump();

    expect(find.text(l10n.deliveryPhotoFailed), findsOneWidget);
    await tapConfirm(tester, 'Confirm Pickup');
    final event = verify(() => bloc.add(captureAny())).captured.single;
    expect((event as ConfirmPickup).photoRef, isNull);
  });

  testWidgets('a closed camera says nothing', (tester) async {
    final photos = MockPhotoManager();
    when(
      () => photos.captureAndCompress(
        deliveryId: any(named: 'deliveryId'),
        type: PhotoType.pickup,
      ),
    ).thenAnswer((_) async => const PhotoResult.cancelled());
    await scanValidCode(tester, VerificationType.pickup, photoManager: photos);

    final addPhoto = find.text('Add Photo');
    await tester.ensureVisible(addPhoto);
    await tester.tap(addPhoto);
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a scan says the QR was read and is checked online, not passed',
      (tester) async {
    await scanValidCode(tester, VerificationType.pickup);

    expect(find.text(l10n.deliveryQrReadCheckedOnline), findsOneWidget);
    expect(find.text('Verification Passed'), findsNothing);
  });

  group('camera error (T-1)', () {
    Future<void> pumpError(
      WidgetTester tester, {
      required bool denied,
      bool web = false,
      List<String>? taps,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: QrCameraErrorView(
              permissionDenied: denied,
              onRetry: () => taps?.add('retry'),
              onTypeCode: () => taps?.add('type'),
              onOpenSettings: web ? null : () => taps?.add('settings'),
            ),
          ),
        ),
      );
    }

    testWidgets('a refused camera says how to allow it, with every way out',
        (tester) async {
      final taps = <String>[];
      await pumpError(tester, denied: true, taps: taps);

      expect(find.text(l10n.qrCameraDeniedTitle), findsOneWidget);
      expect(find.text(l10n.qrCameraDeniedText), findsOneWidget);
      await tester.tap(find.byKey(const Key('qr_camera_settings')));
      await tester.tap(find.byKey(const Key('qr_camera_retry')));
      await tester.tap(find.byKey(const Key('qr_camera_type_code')));
      expect(taps, ['settings', 'retry', 'type']);
    });

    testWidgets('on web the browser settings are named, no settings button',
        (tester) async {
      await pumpError(tester, denied: true, web: true);

      expect(find.text(l10n.qrCameraDeniedTextWeb), findsOneWidget);
      expect(find.byKey(const Key('qr_camera_settings')), findsNothing);
      expect(find.byKey(const Key('qr_camera_type_code')), findsOneWidget);
    });

    testWidgets('a missing or busy camera says so', (tester) async {
      await pumpError(tester, denied: false);

      expect(find.text(l10n.qrCameraUnavailableTitle), findsOneWidget);
      expect(find.text(l10n.qrCameraUnavailableText), findsOneWidget);
      expect(find.byKey(const Key('qr_camera_settings')), findsNothing);
    });

    testWidgets('the scanner builds the panel for its errors', (tester) async {
      await pumpScreen(tester, VerificationType.pickup);
      final builder =
          tester.widget<MobileScanner>(find.byType(MobileScanner)).errorBuilder;
      expect(builder, isNotNull);
      final context = tester.element(find.byType(MobileScanner));

      final denied = builder!(
        context,
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        ),
      );
      final busy = builder(
        context,
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.genericError,
        ),
      );
      expect((denied as QrCameraErrorView).permissionDenied, isTrue);
      expect((busy as QrCameraErrorView).permissionDenied, isFalse);
    });
  });

  group('typed code (T-1)', () {
    Future<void> openTyping(WidgetTester tester, VerificationType type) async {
      await pumpScreen(tester, type);
      await tester.tap(find.byKey(const Key('qr_type_code')));
      await tester.pumpAndSettle();
    }

    Future<void> typeAndCheck(WidgetTester tester, String code) async {
      await tester.enterText(find.byKey(const Key('qr_code_field')), code);
      await tester.tap(find.byKey(const Key('qr_code_check')));
      await tester.pumpAndSettle();
    }

    testWidgets('the check digit catches typos and short codes offline',
        (tester) async {
      await openTyping(tester, VerificationType.pickup);
      expect(find.text(l10n.qrTypeCodePickupHint), findsOneWidget);

      await typeAndCheck(tester, typedCode.substring(0, 8));
      expect(find.text(l10n.qrTypeCodeIncomplete), findsOneWidget);

      final last = int.parse(typedCode[8]);
      final typo = '${typedCode.substring(0, 8)}${(last + 1) % 10}';
      await typeAndCheck(tester, typo);
      expect(find.text(l10n.qrTypeCodeTypo), findsOneWidget);
      verifyNever(() => bloc.add(any()));
    });

    testWidgets('only digits go into the field, at most nine', (tester) async {
      await openTyping(tester, VerificationType.pickup);

      await tester.enterText(
        find.byKey(const Key('qr_code_field')),
        'ab 757-555 9780 12',
      );
      await tester.pump();

      final field =
          tester.widget<TextField>(find.byKey(const Key('qr_code_field')));
      expect(field.controller!.text, '757555978');
    });

    testWidgets('a typed code needs a location before Confirm, then sends it',
        (tester) async {
      await openTyping(tester, VerificationType.pickup);
      await typeAndCheck(tester, typedCode);

      expect(find.text(l10n.deliveryCodeTypedCheckedOnline), findsOneWidget);
      expect(find.text(l10n.qrTypedCodeNeedsGps), findsOneWidget);
      final confirm = find.byKey(const Key('qr_confirm'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      when(() => gps.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.success(
          latitude: 9.0,
          longitude: 38.7,
          accuracy: 12,
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('qr_retry_gps')));
      await tester.tap(find.byKey(const Key('qr_retry_gps')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

      await tapConfirm(tester, 'Confirm Pickup');

      final sent =
          verify(() => bloc.add(captureAny())).captured.single as ConfirmPickup;
      expect(sent.scannedQrCode, typedCode);
      expect(sent.scannedQrNonce, isNull);
      expect(sent.gpsPickup?.latitude, 9.0);
    });

    testWidgets('at a drop-off the buyer is told to type it with the crops',
        (tester) async {
      await openTyping(tester, VerificationType.delivery);

      expect(find.text(l10n.qrTypeCodeDropoffHint), findsOneWidget);
    });

    testWidgets('Scan QR goes back to the camera', (tester) async {
      await openTyping(tester, VerificationType.pickup);
      await tester.tap(find.byKey(const Key('qr_code_back_to_camera')));
      await tester.pumpAndSettle();

      expect(find.byType(MobileScanner), findsOneWidget);
      expect(find.byKey(const Key('qr_code_field')), findsNothing);
    });
  });

  group('the trucker\'s own drop-off code, made at pickup (ESC-35)', () {
    final dropoffCode = HandoffCode.derive(
      nonce: 'd.trucker-nonce',
      deliveryId: delivery.deliveryId,
    );

    // Made at pickup, it never replaces a code the server keeps (no renew).
    void verifyRegistered() => verify(
          () => repository.persistDropoffQrNonce(
            deliveryId: delivery.deliveryId,
            nonce: 'd.trucker-nonce',
            truckerId: 'trucker-001',
          ),
        ).called(1);

    testWidgets('a scanned pickup makes, keeps and registers it',
        (tester) async {
      await scanValidCode(tester, VerificationType.pickup);
      await tapConfirm(tester, 'Confirm Pickup');

      states.add(const PickupConfirmed());
      await tester.pumpAndSettle();

      final kept = await handoffs.read('trucker-001', delivery.deliveryId);
      expect(kept?.token, 'drop-token');
      expect(kept?.nonce, 'd.trucker-nonce');
      expect(kept?.code, dropoffCode);
      // Not the farmer's token, which the buyer's confirm no longer takes.
      expect(kept?.token, isNot('qr-token'));
      verifyRegistered();
    });

    testWidgets('a typed pickup makes one too', (tester) async {
      when(() => gps.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.success(
          latitude: 9.0,
          longitude: 38.7,
          accuracy: 12,
        ),
      );
      await pumpScreen(tester, VerificationType.pickup, pushed: true);
      await tester.tap(find.byKey(const Key('qr_type_code')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('qr_code_field')), typedCode);
      await tester.tap(find.byKey(const Key('qr_code_check')));
      await tester.pumpAndSettle();
      await tapConfirm(tester, 'Confirm Pickup');

      states.add(const PickupConfirmed());
      await tester.pumpAndSettle();

      final kept = await handoffs.read('trucker-001', delivery.deliveryId);
      expect(kept?.nonce, 'd.trucker-nonce');
      expect(kept?.code, dropoffCode);
      verifyRegistered();
      expect(find.text(l10n.qrPickupSavedCheckOnline), findsOneWidget);
    });

    testWidgets('a code that cannot be made never fails the pickup',
        (tester) async {
      when(() => qr.generateQrToken(any(), dropoff: true))
          .thenThrow(StateError('no device key'));
      await pumpScreen(tester, VerificationType.pickup, pushed: true);
      tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        const BarcodeCapture(barcodes: [Barcode(rawValue: 'qr-token')]),
      );
      await tester.pumpAndSettle();
      await tapConfirm(tester, 'Confirm Pickup');

      states.add(const PickupConfirmed());
      await tester.pumpAndSettle();

      // The screen closed as for any confirmed pickup.
      expect(find.byType(QrScanScreen), findsNothing);
      expect(await handoffs.read('trucker-001', delivery.deliveryId), isNull);
    });

    testWidgets('a buyer confirm makes nothing', (tester) async {
      await scanValidCode(tester, VerificationType.delivery);
      await tapConfirm(tester, 'Confirm Delivery');

      states.add(const DeliveryConfirmed());
      await tester.pumpAndSettle();

      expect(await handoffs.read('trucker-001', delivery.deliveryId), isNull);
      verifyNever(() => qr.generateQrToken(any(), dropoff: true));
    });
  });

  group('the buyer at a trucker\'s drop-off (ESC-35)', () {
    Future<void> failWith(
      WidgetTester tester,
      String code,
      String message, {
      VerificationType type = VerificationType.delivery,
    }) async {
      await scanValidCode(tester, type);
      await tapConfirm(
        tester,
        type == VerificationType.delivery
            ? 'Confirm Delivery'
            : 'Confirm Pickup',
      );
      states.add(DeliveryError(message: message, code: code));
      await tester.pumpAndSettle();
    }

    // The refusal opens the failed page (TruckerQrFailedM): its reason
    // line is the server's reason, then "Nothing was lost."
    String reason(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const Key('qr_scan_failed_reason')))
        .data!;

    testWidgets('a wait for the trucker\'s code names the trucker',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.qrPending,
        "DELIVERY_NONCE_PENDING: Waiting for the trucker's drop-off QR code to "
        'sync. Will retry automatically.',
      );

      expect(reason(tester), contains(l10n.deliveryErrorDropoffQrPending));
      expect(reason(tester), isNot(contains(l10n.deliveryErrorQrPending)));
    });

    testWidgets('a wait for the farmer\'s QR keeps its own text',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.qrPending,
        "DELIVERY_NONCE_PENDING: Waiting for the farmer's QR code to sync. "
        'Will retry automatically.',
      );

      expect(find.byKey(const Key('qr_scan_failed')), findsOneWidget);
      expect(reason(tester), contains(l10n.deliveryErrorQrPending));
      expect(
        reason(tester),
        isNot(contains(l10n.deliveryErrorDropoffQrPending)),
      );
    });

    // The same server code, not about a code: the scan was good, so the
    // confirm page stays, with its photo and GPS fix, and Confirm works.
    for (final message in [
      'DELIVERY_NONCE_PENDING: The payment check could not be completed. '
          'Will retry automatically.',
      'DELIVERY_NONCE_PENDING: Waiting for the pickup to sync. '
          'Will retry automatically.',
    ]) {
      testWidgets('a wait that is not about the code stays: $message',
          (tester) async {
        await failWith(tester, DeliveryErrorCode.qrPending, message);

        expect(find.byKey(const Key('qr_scan_failed')), findsNothing);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.byKey(const Key('qr_confirm')), findsOneWidget);
      });
    }

    testWidgets('the trucker\'s lock is renewed by the trucker',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.codeLocked,
        'DELIVERY_CODE_LOCKED: Too many wrong codes for this drop-off. Scan '
        "the trucker's drop-off QR, or ask the trucker for a new code.",
      );

      expect(reason(tester), contains(l10n.deliveryErrorDropoffCodeLocked));
    });

    testWidgets('a store without typed codes keeps the shared lock text',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.codeLocked,
        'DELIVERY_CODE_LOCKED: Typed codes cannot be checked for this '
        'delivery. Scan the QR code.',
      );

      expect(reason(tester), contains(l10n.deliveryErrorCodeLocked));
      expect(
        reason(tester),
        isNot(contains(l10n.deliveryErrorDropoffCodeLocked)),
      );
    });

    testWidgets('the pickup keeps the farmer\'s wait text', (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.qrPending,
        "DELIVERY_NONCE_PENDING: Waiting for the trucker's drop-off QR code to "
        'sync. Will retry automatically.',
        type: VerificationType.pickup,
      );

      expect(reason(tester), contains(l10n.deliveryErrorQrPending));
    });

    // TruckerQrFailedM: a refusal of the code after Confirm is the failed
    // page, not a snackbar.
    testWidgets('a refused code opens the failed page; Try again rescans',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.codeMismatch,
        'DELIVERY_CODE_MISMATCH: The code does not match this delivery.',
        type: VerificationType.pickup,
      );

      expect(find.byKey(const Key('qr_scan_failed')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('qr_confirm')), findsNothing);
      expect(find.text(l10n.qrFailedTitle), findsOneWidget);
      expect(
        reason(tester),
        '${l10n.deliveryErrorCodeMismatch} ${l10n.qrFailedNothingLost}',
      );

      await tester.tap(find.byKey(const Key('qr_failed_retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('qr_scan_failed')), findsNothing);
      expect(find.byType(MobileScanner), findsOneWidget);
    });

    testWidgets('a locked drop-off code opens the failed page too',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.codeLockedDropoff,
        'DELIVERY_CODE_LOCKED_DROPOFF: locked',
      );

      expect(find.byKey(const Key('qr_scan_failed')), findsOneWidget);
      expect(
        reason(tester),
        contains(
          localizeDeliveryError(l10n, DeliveryErrorCode.codeLockedDropoff),
        ),
      );
    });

    testWidgets('a refusal that is not about the code stays a snackbar',
        (tester) async {
      await failWith(
        tester,
        DeliveryErrorCode.gpsPickupFar,
        'DELIVERY_GPS_PROXIMITY: pickup_far: too far',
        type: VerificationType.pickup,
      );

      expect(find.byKey(const Key('qr_scan_failed')), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text(l10n.deliveryErrorGpsPickupFar), findsOneWidget);
      // Still on the confirm page, Confirm usable again.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('qr_confirm')))
            .onPressed,
        isNotNull,
      );
    });
  });

  group('location stamped at the scan (FRD-11)', () {
    Future<void> scanWithoutSettling(WidgetTester tester) async {
      await pumpScreen(tester, VerificationType.pickup);
      tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        const BarcodeCapture(barcodes: [Barcode(rawValue: 'qr-token')]),
      );
      // Not pumpAndSettle: the location spinner keeps animating.
      await tester.pump();
      await tester.pump();
    }

    bool confirmEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.byKey(const Key('qr_confirm')))
            .onPressed !=
        null;

    ConfirmPickup sentPickup() =>
        verify(() => bloc.add(captureAny())).captured.single as ConfirmPickup;

    testWidgets('Confirm waits for the fix, then sends it with the pickup',
        (tester) async {
      final fix = Completer<GpsCaptureResult>();
      when(() => gps.captureCurrentPosition()).thenAnswer((_) => fix.future);
      await scanWithoutSettling(tester);

      expect(confirmEnabled(tester), isFalse);
      await tester.tap(find.byKey(const Key('qr_confirm')));
      await tester.pump();
      verifyNever(() => bloc.add(any()));

      fix.complete(
        const GpsCaptureResult.success(
          latitude: 9.0,
          longitude: 38.7,
          accuracy: 12,
        ),
      );
      await tester.pumpAndSettle();
      expect(confirmEnabled(tester), isTrue);
      await tapConfirm(tester, 'Confirm Pickup');

      final pickup = sentPickup();
      expect(pickup.gpsPickup?.latitude, 9.0);
      expect(pickup.gpsPickup?.longitude, 38.7);
      expect(pickup.scannedQrNonce, 'nonce-1');
      // FUP-440: the capture itself goes along, for its status and accuracy.
      expect(pickup.gpsCapture?.gpsStatus, 'fix');
      expect(pickup.gpsCapture?.accuracy, 12);
    });

    testWidgets('no fix: a scanned pickup still confirms without one',
        (tester) async {
      await scanValidCode(tester, VerificationType.pickup);

      expect(confirmEnabled(tester), isTrue);
      await tapConfirm(tester, 'Confirm Pickup');

      final pickup = sentPickup();
      expect(pickup.gpsPickup, isNull);
      expect(pickup.scannedQrNonce, 'nonce-1');
    });

    testWidgets('a capture that fails ends the wait', (tester) async {
      when(() => gps.captureCurrentPosition())
          .thenAnswer((_) async => throw Exception('permission busy'));
      await scanValidCode(tester, VerificationType.pickup);

      expect(confirmEnabled(tester), isTrue);
      expect(find.text(l10n.qrLocationOptionalMissing), findsOneWidget);
      expect(find.text(l10n.qrLocationNoSignal), findsOneWidget);
    });

    testWidgets('a capture that never ends stops the wait at the cap',
        (tester) async {
      final never = Completer<GpsCaptureResult>();
      when(() => gps.captureCurrentPosition()).thenAnswer((_) => never.future);
      await scanWithoutSettling(tester);
      expect(confirmEnabled(tester), isFalse);

      await tester.pump(QrScanScreen.gpsWaitCap);
      await tester.pumpAndSettle();

      expect(confirmEnabled(tester), isTrue);
      expect(find.text(l10n.qrLocationNoSignal), findsOneWidget);
    });
  });

  // The server refuses a self-pickup confirm without a fix, so the screen
  // waits for one, says why there is none and offers a retry.
  group('a self-pickup waits for a fix (FUP-138)', () {
    const panel = Key('qr_location_needed');
    const retryKey = Key('qr_retry_gps');
    const settingsKey = Key('qr_location_settings');

    Delivery selfPickup() => _delivery()
      ..deliveryType = DeliveryConstants.selfPickupDeliveryType
      ..truckerId = ''
      ..truckerName = ''
      ..status = DeliveryStatus.pending;

    void noFix(String reason) => when(() => gps.captureCurrentPosition())
        .thenAnswer((_) async => GpsCaptureResult.unavailable(reason));

    void fixComes() => when(() => gps.captureCurrentPosition()).thenAnswer(
          (_) async => const GpsCaptureResult.success(
            latitude: 9.0,
            longitude: 38.7,
            accuracy: 12,
          ),
        );

    Future<void> scanSelfPickup(WidgetTester tester) => scanValidCode(
          tester,
          VerificationType.delivery,
          subject: selfPickup(),
        );

    bool confirmEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.byKey(const Key('qr_confirm')))
            .onPressed !=
        null;

    String? reasonText(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('qr_location_reason'))).data;

    Future<void> tapRetry(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(retryKey));
      await tester.tap(find.byKey(retryKey));
      await tester.pumpAndSettle();
    }

    final reasons = {
      GpsCaptureResult.locationOffReason: l10n.checkInNeedsLocation,
      GpsCaptureResult.permissionDeniedReason: l10n.deliveryGpsPermissionDenied,
      GpsCaptureResult.permanentlyDeniedReason: l10n.checkInLocationBlocked,
      GpsCaptureResult.noSignalReason: l10n.qrLocationNoSignal,
    };

    for (final MapEntry(key: reason, value: text) in reasons.entries) {
      testWidgets('no fix ($reason): Confirm stays off and says why',
          (tester) async {
        noFix(reason);
        await scanSelfPickup(tester);

        expect(find.text(l10n.qrSelfPickupNeedsGps), findsOneWidget);
        expect(reasonText(tester), text);
        expect(find.byKey(retryKey), findsOneWidget);
        expect(
          find.byKey(settingsKey),
          reason == GpsCaptureResult.permanentlyDeniedReason
              ? findsOneWidget
              : findsNothing,
          reason: 'only a permission denied for good needs the settings',
        );
        expect(find.text(l10n.deliveryGpsUnavailable), findsNothing);
        expect(confirmEnabled(tester), isFalse);

        await tester.tap(find.byKey(const Key('qr_confirm')));
        await tester.pump();
        expect(gate.prompts, 0);
        verifyNever(() => bloc.add(any()));
      });
    }

    testWidgets('denied for good: Open settings opens the app settings',
        (tester) async {
      noFix(GpsCaptureResult.permanentlyDeniedReason);
      when(() => gps.openAppSettings()).thenAnswer((_) async => true);
      await scanSelfPickup(tester);

      await tester.ensureVisible(find.byKey(settingsKey));
      await tester.tap(find.byKey(settingsKey));
      await tester.pump();

      verify(() => gps.openAppSettings()).called(1);
      verifyNever(() => bloc.add(any()));
    });

    testWidgets('Try location again, then Confirm sends the fix',
        (tester) async {
      noFix(GpsCaptureResult.locationOffReason);
      await scanSelfPickup(tester);
      expect(confirmEnabled(tester), isFalse);

      fixComes();
      await tapRetry(tester);

      expect(find.byKey(panel), findsNothing);
      expect(confirmEnabled(tester), isTrue);
      await tapConfirm(tester, l10n.deliveryConfirmDelivery);

      expect(gate.prompts, 1, reason: 'the device lock still comes first');
      final sent = verify(() => bloc.add(captureAny())).captured.single
          as ConfirmDelivery;
      expect(sent.gpsDropoff?.latitude, 9.0);
      expect(sent.gpsDropoff?.longitude, 38.7);
      expect(sent.scannedQrNonce, 'nonce-1');
      expect(sent.gpsCapture?.gpsStatus, 'fix', reason: 'the retried capture');
      verify(() => gps.captureCurrentPosition()).called(2);
    });

    testWidgets('a retry still without a fix says the new reason',
        (tester) async {
      noFix(GpsCaptureResult.permissionDeniedReason);
      await scanSelfPickup(tester);
      expect(reasonText(tester), l10n.deliveryGpsPermissionDenied);

      noFix(GpsCaptureResult.noSignalReason);
      await tapRetry(tester);

      expect(reasonText(tester), l10n.qrLocationNoSignal);
      expect(confirmEnabled(tester), isFalse);
    });

    testWidgets('a capture that never ends: at the cap Confirm stays off',
        (tester) async {
      final never = Completer<GpsCaptureResult>();
      when(() => gps.captureCurrentPosition()).thenAnswer((_) => never.future);
      await pumpScreen(
        tester,
        VerificationType.delivery,
        subject: selfPickup(),
      );
      tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        const BarcodeCapture(barcodes: [Barcode(rawValue: 'qr-token')]),
      );
      // Not pumpAndSettle: the location spinner keeps animating.
      await tester.pump();
      await tester.pump();
      expect(confirmEnabled(tester), isFalse);

      await tester.pump(QrScanScreen.gpsWaitCap);
      await tester.pumpAndSettle();

      expect(confirmEnabled(tester), isFalse);
      expect(reasonText(tester), l10n.qrLocationNoSignal);
    });

    testWidgets('a typed self-pickup code says why too', (tester) async {
      noFix(GpsCaptureResult.permissionDeniedReason);
      await pumpScreen(
        tester,
        VerificationType.delivery,
        subject: selfPickup(),
      );
      await tester.tap(find.byKey(const Key('qr_type_code')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.qrTypeCodeSelfPickupHint), findsOneWidget);
      await tester.enterText(find.byKey(const Key('qr_code_field')), typedCode);
      await tester.tap(find.byKey(const Key('qr_code_check')));
      await tester.pumpAndSettle();

      expect(reasonText(tester), l10n.deliveryGpsPermissionDenied);
      expect(find.text(l10n.qrTypedCodeNeedsGps), findsNothing);
      expect(confirmEnabled(tester), isFalse);
    });

    group('on web', () {
      Future<void> pumpWebView(
        WidgetTester tester,
        GpsUnavailableCause cause, {
        List<String>? taps,
      }) =>
          tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: QrLocationNeededView(
                  headline: l10n.qrSelfPickupNeedsGps,
                  cause: cause,
                  onRetry: () => taps?.add('retry'),
                ),
              ),
            ),
          );

      testWidgets('denied for good names the site settings, no button',
          (tester) async {
        final taps = <String>[];
        await pumpWebView(
          tester,
          GpsUnavailableCause.deniedForever,
          taps: taps,
        );

        expect(find.text(l10n.qrSelfPickupNeedsGps), findsOneWidget);
        expect(find.text(l10n.checkInLocationBlockedWeb), findsOneWidget);
        expect(find.text(l10n.checkInLocationBlocked), findsNothing);
        expect(find.byKey(settingsKey), findsNothing);
        await tester.tap(find.byKey(retryKey));
        expect(taps, ['retry']);
      });

      for (final (cause, text) in [
        (
          GpsUnavailableCause.permissionDenied,
          l10n.deliveryGpsPermissionDenied
        ),
        (GpsUnavailableCause.noSignal, l10n.qrLocationNoSignal),
      ]) {
        testWidgets('$cause reads as on the phone', (tester) async {
          await pumpWebView(tester, cause);

          expect(find.text(text), findsOneWidget);
          expect(find.byKey(settingsKey), findsNothing);
          expect(find.byKey(retryKey), findsOneWidget);
        });
      }
    });
  });

  // A scanned trucker pickup or drop-off still confirms without a fix (GPS
  // is optional evidence there, FUP-138), and says why there is none with
  // the retry (FUP-447).
  group('the other legs keep GPS optional (FUP-138)', () {
    testWidgets('a buyer at a trucker\'s drop-off confirms without a fix',
        (tester) async {
      when(() => gps.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.unavailable(
          GpsCaptureResult.permanentlyDeniedReason,
        ),
      );
      await scanValidCode(tester, VerificationType.delivery);

      expect(find.text(l10n.qrLocationOptionalMissing), findsOneWidget);
      expect(find.text(l10n.dropoffCheckInLocationBlocked), findsOneWidget);
      expect(find.text(l10n.deliveryGpsUnavailable), findsNothing);
      await tapConfirm(tester, l10n.deliveryConfirmDelivery);

      final sent = verify(() => bloc.add(captureAny())).captured.single
          as ConfirmDelivery;
      expect(sent.gpsDropoff, isNull);
      expect(sent.scannedQrNonce, 'nonce-1');
      // FUP-440: why there is no fix goes along.
      expect(sent.gpsCapture?.gpsStatus, 'denied_forever');
    });

    testWidgets('a trucker\'s pickup confirms without a fix', (tester) async {
      when(() => gps.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.unavailable(
          GpsCaptureResult.locationOffReason,
        ),
      );
      await scanValidCode(tester, VerificationType.pickup);

      expect(find.text(l10n.checkInNeedsLocation), findsOneWidget);
      await tapConfirm(tester, l10n.deliveryConfirmPickup);

      final sent =
          verify(() => bloc.add(captureAny())).captured.single as ConfirmPickup;
      expect(sent.gpsPickup, isNull);
      expect(sent.gpsCapture?.gpsStatus, 'services_off');
    });
  });

  // SPK-01 1.5: the trucker's pickup and the buyer's drop-off, scanned or
  // typed, name the cause and offer the right action, with the check-in
  // cards' texts (at the farm or at the drop-off).
  group('every leg says why there is no fix (FUP-447)', () {
    const reasonKey = Key('qr_location_reason');
    const retryKey = Key('qr_retry_gps');
    const settingsKey = Key('qr_location_settings');

    void noFix(String reason) => when(() => gps.captureCurrentPosition())
        .thenAnswer((_) async => GpsCaptureResult.unavailable(reason));

    Future<void> reach(
      WidgetTester tester,
      VerificationType type, {
      required bool typed,
    }) async {
      if (!typed) return scanValidCode(tester, type);
      await pumpScreen(tester, type);
      await tester.tap(find.byKey(const Key('qr_type_code')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('qr_code_field')), typedCode);
      await tester.tap(find.byKey(const Key('qr_code_check')));
      await tester.pumpAndSettle();
    }

    bool confirmEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.byKey(const Key('qr_confirm')))
            .onPressed !=
        null;

    final farm = {
      GpsCaptureResult.locationOffReason: l10n.checkInNeedsLocation,
      GpsCaptureResult.permissionDeniedReason: l10n.deliveryGpsPermissionDenied,
      GpsCaptureResult.permanentlyDeniedReason: l10n.checkInLocationBlocked,
      GpsCaptureResult.noSignalReason: l10n.qrLocationNoSignal,
    };
    final dropoff = {
      GpsCaptureResult.locationOffReason: l10n.dropoffCheckInNeedsLocation,
      GpsCaptureResult.permissionDeniedReason: l10n.deliveryGpsPermissionDenied,
      GpsCaptureResult.permanentlyDeniedReason:
          l10n.dropoffCheckInLocationBlocked,
      GpsCaptureResult.noSignalReason: l10n.qrLocationNoSignal,
    };
    final legs = [
      ('trucker pickup, scanned', VerificationType.pickup, false, farm),
      ('trucker pickup, typed', VerificationType.pickup, true, farm),
      ('drop-off, scanned', VerificationType.delivery, false, dropoff),
      ('drop-off, typed', VerificationType.delivery, true, dropoff),
    ];

    for (final (leg, type, typed, reasons) in legs) {
      for (final MapEntry(key: reason, value: text) in reasons.entries) {
        testWidgets('$leg, $reason: names the cause and the way out',
            (tester) async {
          noFix(reason);
          await reach(tester, type, typed: typed);

          expect(
            find.text(
              typed ? l10n.qrTypedCodeNeedsGps : l10n.qrLocationOptionalMissing,
            ),
            findsOneWidget,
          );
          expect(tester.widget<Text>(find.byKey(reasonKey)).data, text);
          expect(find.text(l10n.deliveryGpsUnavailable), findsNothing);
          expect(find.byKey(retryKey), findsOneWidget);
          expect(
            find.byKey(settingsKey),
            reason == GpsCaptureResult.permanentlyDeniedReason
                ? findsOneWidget
                : findsNothing,
            reason: 'only a permission denied for good needs the settings',
          );
          expect(
            confirmEnabled(tester),
            !typed,
            reason: 'only a typed code waits for a fix',
          );
        });
      }
    }

    testWidgets('a scanned pickup: Open settings, then Try location again',
        (tester) async {
      noFix(GpsCaptureResult.permanentlyDeniedReason);
      when(() => gps.openAppSettings()).thenAnswer((_) async => true);
      await scanValidCode(tester, VerificationType.pickup);

      await tester.ensureVisible(find.byKey(settingsKey));
      await tester.tap(find.byKey(settingsKey));
      await tester.pump();
      verify(() => gps.openAppSettings()).called(1);

      when(() => gps.captureCurrentPosition()).thenAnswer(
        (_) async => const GpsCaptureResult.success(
          latitude: 9.0,
          longitude: 38.7,
          accuracy: 12,
        ),
      );
      await tester.ensureVisible(find.byKey(retryKey));
      await tester.tap(find.byKey(retryKey));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('qr_location_needed')), findsNothing);
      await tapConfirm(tester, l10n.deliveryConfirmPickup);
      final sent =
          verify(() => bloc.add(captureAny())).captured.single as ConfirmPickup;
      expect(sent.gpsPickup?.latitude, 9.0);
      expect(sent.gpsCapture?.gpsStatus, 'fix');
    });

    // Web: no settings page, the text names the browser's site settings.
    for (final (atDropoff, text) in [
      (false, l10n.checkInLocationBlockedWeb),
      (true, l10n.dropoffCheckInLocationBlockedWeb),
    ]) {
      testWidgets(
          'on web, blocked ${atDropoff ? 'at the drop-off' : 'at the farm'}'
          ': the site settings, no button', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: QrLocationNeededView(
                headline: l10n.qrLocationOptionalMissing,
                cause: GpsUnavailableCause.deniedForever,
                atDropoff: atDropoff,
                onRetry: () {},
              ),
            ),
          ),
        );

        expect(find.text(l10n.qrLocationOptionalMissing), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(find.byKey(settingsKey), findsNothing);
        expect(find.byKey(retryKey), findsOneWidget);
      });
    }
  });

  // Design canvas page M (TruckerQrFailedM): what a failed scan shows.
  group('scan failed', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    Future<void> scanGarbage(
      WidgetTester tester,
      VerificationType type,
      String errorCode,
    ) async {
      when(() => qr.parseQrToken(any(), any())).thenReturn(
        QrParseResult.invalid('bad', errorCode: errorCode),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpScreen(tester, type);
      final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
      scanner.onDetect!(
        const BarcodeCapture(barcodes: [Barcode(rawValue: 'not-a-handoff')]),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a QR of another delivery: why, nothing lost, the ways out',
        (tester) async {
      await scanGarbage(
        tester,
        VerificationType.pickup,
        QrErrorCode.wrongDelivery,
      );

      expect(find.byKey(const Key('qr_scan_failed')), findsOneWidget);
      expect(find.text(l10n.qrFailedPickupScan), findsOneWidget);
      expect(find.text(l10n.qrFailedTitle), findsOneWidget);
      expect(
        find.text(
          '${l10n.deliveryQrWrongDelivery}. ${l10n.qrFailedNothingLost}',
        ),
        findsOneWidget,
      );
      expect(find.text(l10n.deliveryTryAgain), findsOneWidget);
      // The trucker goes back to the trip.
      expect(find.text(l10n.qrFailedBackToTrip), findsOneWidget);
      expect(find.text(l10n.qrTypeCodeInstead), findsOneWidget);
      expect(find.text(l10n.qrFailedOfflineNote), findsOneWidget);
      // Nothing was sent.
      verifyNever(() => bloc.add(any()));
      for (final key in ['qr_failed_retry', 'qr_failed_back']) {
        expect(
          tester.getSize(find.byKey(Key(key))).height,
          greaterThanOrEqualTo(48),
        );
      }
    });

    testWidgets('Try again goes back to the camera', (tester) async {
      await scanGarbage(
        tester,
        VerificationType.pickup,
        QrErrorCode.invalidFormat,
      );
      expect(
        find.textContaining(l10n.deliveryQrInvalidFormat),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('qr_failed_retry')));
      await tester.pump();

      expect(find.byKey(const Key('qr_scan_failed')), findsNothing);
      expect(find.byType(MobileScanner), findsOneWidget);
    });

    testWidgets('the typed code is one tap away', (tester) async {
      await scanGarbage(
        tester,
        VerificationType.pickup,
        QrErrorCode.processFailed,
      );

      await tester.tap(find.byKey(const Key('qr_failed_type_code')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('qr_code_field')), findsOneWidget);
    });

    testWidgets('a buyer at a delivery reads Delivery scan and Back',
        (tester) async {
      await scanGarbage(
        tester,
        VerificationType.delivery,
        QrErrorCode.wrongDelivery,
      );

      expect(find.text(l10n.qrFailedDeliveryScan), findsOneWidget);
      expect(find.text(l10n.qrFailedBackToTrip), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('qr_failed_back')),
          matching: find.text(l10n.back),
        ),
        findsOneWidget,
      );
    });

    testWidgets('fits a small phone with large Amharic text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final am = lookupAppLocalizations(const Locale('am'));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('am'),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: Scaffold(
              body: SafeArea(
                child: QrScanFailedView(
                  pickup: true,
                  reason: am.deliveryQrWrongDelivery,
                  backLabel: am.qrFailedBackToTrip,
                  onRetry: () {},
                  onBack: () {},
                  onTypeCode: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text(am.qrFailedTitle), findsOneWidget);
    });
  });

  // FUP-687: a role change of the session closes the scan screen while its
  // confirm is sent (the trucker's pickup, the buyer's delivery); the
  // answer comes during its closing animation and must not close the page
  // under it.
  for (final (type, answer) in [
    (VerificationType.pickup, const PickupConfirmed()),
    (VerificationType.delivery, const DeliveryConfirmed()),
  ]) {
    testWidgets(
        '${type.name} confirmed after a role change closed it: the page '
        'under it stays', (tester) async {
      await pumpScreen(tester, type, pushed: true);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));

      navigator.popUntil((route) => route.isFirst);
      await tester.pump();
      expect(find.byType(QrScanScreen), findsOneWidget);
      states.add(answer);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(QrScanScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    });
  }
}
