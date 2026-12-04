import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/payment.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_state.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/create_crop_listing_screen.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_bloc.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/bloc/escrow_state.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/screens/escrow_status_screen.dart';
import 'package:wereda_connect/features/escrow_payment/presentation/screens/initiate_payment_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/create_trip_screen.dart';

import 'crop_photo_fixtures.dart';

class _MockCropListingBloc extends Mock implements CropListingBloc {}

class _MockTripListingBloc extends Mock implements TripListingBloc {}

class _MockEscrowBloc extends Mock implements EscrowBloc {}

class _MockGpsCaptureService extends Mock implements GpsCaptureService {}

/// FUP-687: a screen of [role] that closes itself, or puts another screen
/// in its place, from a bloc listener on its answer, for the shells' role
/// change tests. A farmer's new crop listing and a trucker's new trip close
/// their screen once saved (CropListingCreated, TripCreated); a buyer's
/// payment for a delivery puts its status in the screen's place
/// (PaymentInitiated). The answer comes when the test says so.
class SelfClosingOnAnswer {
  SelfClosingOnAnswer(this.role) {
    when(() => _crops.state).thenReturn(const CropListingInitial());
    when(() => _crops.stream).thenAnswer((_) => _cropStates.stream);
    when(() => _trips.state).thenReturn(const TripListingInitial());
    when(() => _trips.stream).thenAnswer((_) => _tripStates.stream);
    when(() => _escrow.state).thenReturn(const EscrowInitial());
    when(() => _escrow.stream).thenAnswer((_) => _escrowStates.stream);
    when(() => _gps.captureCurrentPosition()).thenAnswer(
      (_) async => const GpsCaptureResult.unavailable('no fix in tests'),
    );
    addTearDown(_cropStates.close);
    addTearDown(_tripStates.close);
    addTearDown(_escrowStates.close);
  }

  final UserRole role;
  final _crops = _MockCropListingBloc();
  final _trips = _MockTripListingBloc();
  final _escrow = _MockEscrowBloc();
  final _gps = _MockGpsCaptureService();
  final _cropStates = StreamController<CropListingState>.broadcast();
  final _tripStates = StreamController<TripListingState>.broadcast();
  final _escrowStates = StreamController<EscrowState>.broadcast();

  /// True when its answer puts another screen in its place.
  bool get replaces => role == UserRole.buyer;

  Widget _screen() => switch (role) {
        UserRole.farmer => BlocProvider<CropListingBloc>.value(
            value: _crops,
            child: CreateCropListingScreen(
              gpsCaptureService: _gps,
              photoPicker: FakeCropPhotoPicker(),
            ),
          ),
        UserRole.trucker => BlocProvider<TripListingBloc>.value(
            value: _trips,
            child: const CreateTripScreen(
              truckerName: 'Tadesse Worku',
              truckerPhone: '+251911000000',
            ),
          ),
        UserRole.buyer => BlocProvider<EscrowBloc>.value(
            value: _escrow,
            child: const InitiatePaymentScreen(
              deliveryId: 'delivery-001-abcd',
              buyerId: 'u-1',
              farmerId: 'farmer-1',
              farmerName: 'Abebe Kebede',
              amount: 1500,
            ),
          ),
      };

  /// The button that opens it, labelled [label].
  Widget opener(String label) => Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => _screen()),
          ),
          child: Text(label),
        ),
      );

  /// It, while it is open.
  Finder get shown => find.byType(
        switch (role) {
          UserRole.farmer => CreateCropListingScreen,
          UserRole.trucker => CreateTripScreen,
          UserRole.buyer => InitiatePaymentScreen,
        },
      );

  /// The screen its answer puts in its place (the buyer's).
  Finder get replacement => find.byType(EscrowStatusScreen);

  /// Opens it from [label].
  Future<void> open(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(shown, findsOneWidget);
  }

  /// Lets its answer through: it then closes itself, or puts another
  /// screen in its place.
  void answer() => switch (role) {
        UserRole.farmer =>
          _cropStates.add(CropListingCreated(listing: CropListing())),
        UserRole.trucker => _tripStates.add(
            TripCreated(trip: Trip()..tripId = 'trip-1'),
          ),
        UserRole.buyer => _escrowStates.add(
            PaymentInitiated(
              payment: Payment()
                ..paymentId = 'payment-1'
                ..deliveryId = 'delivery-001-abcd',
            ),
          ),
      };
}
