import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/screens/otp_verification_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/fayida_id_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/registration_flow.dart';
import 'package:wereda_connect/features/auth/screens/registration/role_details_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

import '../../../../helpers/pump_until.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _FakeAuthEvent extends Fake implements AuthEvent {}

/// WC-281, `specs/contracts/lite-mode.md` section 1: Lite registration has
/// no Fayda step and no driving licence scan; the SMS code screen follows
/// without its Fayda note.
///
/// No app_links channel is mocked here on purpose: the Lite flow must not
/// listen for the Fayda deep link.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockAuthBloc bloc;
  late StreamController<AuthState> states;
  late List<AuthRegisterRequested> registrations;

  setUpAll(() => registerFallbackValue(_FakeAuthEvent()));

  setUp(() {
    Environment.debugLiteOverride = true;
    bloc = _MockAuthBloc();
    states = StreamController<AuthState>.broadcast();
    when(() => bloc.state).thenReturn(const AuthUnauthenticated());
    when(() => bloc.stream).thenAnswer((_) => states.stream);
    when(() => bloc.isClosed).thenReturn(false);
    registrations = [];
    when(() => bloc.add(any())).thenAnswer((inv) {
      final event = inv.positionalArguments.first;
      if (event is AuthRegisterRequested) registrations.add(event);
    });
  });

  tearDown(() {
    Environment.debugLiteOverride = null;
    unawaited(states.close());
  });

  Widget flow() => BlocProvider<AuthBloc>.value(
        value: bloc,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RegistrationFlow(lite: true),
        ),
      );

  Future<void> pickRole(WidgetTester tester, String role) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(flow());
    await pumpUntilFound(tester, find.text(role));
    await tester.tap(find.text(role));
    await pumpUntilFound(tester, find.text('Continue'));
    await tester.tap(find.text('Continue'));
    // The next step's page slides in: wait for it, not for the header.
    await pumpUntilFound(
      tester,
      role == 'Buyer'
          ? find.byType(RoleDetailsScreen)
          : find.byKey(const Key('register_phone')),
    );
  }

  Future<void> fillPersonalInfo(
    WidgetTester tester, {
    String name = 'Abebe Kebede',
  }) async {
    await tester.enterText(
      find.byKey(const Key('register_phone')),
      '0912345678',
    );
    await tester.enterText(
      find.byKey(const Key('register_display_name')),
      name,
    );
    await tester.enterText(find.byKey(const Key('register_wereda')), 'Adama');
    await tester.enterText(
      find.byKey(const Key('register_password')),
      'secure123',
    );
    await tester.enterText(
      find.byKey(const Key('register_confirm_password')),
      'secure123',
    );
    await tester.pump();
    await tester.tap(find.text('Register'));
    await pumpUntil(tester, () => registrations.isNotEmpty);
  }

  AuthRegisterRequested registration() => registrations.single;

  void expectNoFayda() {
    expect(find.byType(FayidaIdScreen), findsNothing);
    expect(find.textContaining('Fayda'), findsNothing);
  }

  testWidgets('a farmer goes from the role straight to personal info',
      (tester) async {
    await pickRole(tester, 'Farmer');

    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.byKey(const Key('register_phone')), findsOneWidget);
    expectNoFayda();

    await fillPersonalInfo(tester);
    final sent = registration();
    expect(sent.faydaVerificationToken, isNull);
    expect(sent.name, 'Abebe Kebede');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a name the server requires is an error on the name field',
      (tester) async {
    await pickRole(tester, 'Farmer');
    await fillPersonalInfo(tester);

    states.add(
      const AuthError(
        errorCode: 'AUTH_007',
        errorMessage: 'displayName is required.',
      ),
    );
    await pumpUntilFound(tester, find.text('This field is required'));

    final field = find.byKey(const Key('register_display_name'));
    expect(
      find.descendant(of: field, matching: find.text('This field is required')),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);

    // Typing a name clears it.
    await tester.enterText(field, 'Abebe');
    await pumpUntilGone(tester, find.text('This field is required'));
    expect(
      find.descendant(of: field, matching: find.text('This field is required')),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('any other AUTH_007 is still the general message',
      (tester) async {
    await pickRole(tester, 'Farmer');
    await fillPersonalInfo(tester);

    states.add(
      const AuthError(
        errorCode: 'AUTH_007',
        errorMessage: 'Registration could not be completed.',
      ),
    );
    await pumpUntilFound(tester, find.byType(SnackBar));

    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a trucker is not asked for a driving licence', (tester) async {
    await pickRole(tester, 'Trucker');

    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.byType(RoleDetailsScreen), findsNothing);
    expect(find.text('Scan License'), findsNothing);
    expect(find.byKey(const Key('register_phone')), findsOneWidget);
    expectNoFayda();

    await fillPersonalInfo(tester);
    final sent = registration();
    expect(sent.drivingLicensePath, isNull);
    expect(sent.faydaVerificationToken, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a buyer still passes the buyer details step', (tester) async {
    await pickRole(tester, 'Buyer');

    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(find.byType(RoleDetailsScreen), findsOneWidget);
    expectNoFayda();

    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byKey(const Key('register_phone')));
    expect(find.text('Step 3 of 3'), findsOneWidget);
    expect(find.byKey(const Key('register_phone')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a phone number in the display name is allowed', (tester) async {
    await pickRole(tester, 'Farmer');
    await fillPersonalInfo(tester, name: 'Abebe 0911234567');

    expect(registration().name, 'Abebe 0911234567');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the SMS code screen opens without the Fayda note',
      (tester) async {
    await pickRole(tester, 'Farmer');

    final otp = AuthOtpVerificationRequired(
      phoneNumber: '+251911234567',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
    );
    when(() => bloc.state).thenReturn(otp);
    states.add(otp);
    await pumpUntilFound(tester, find.byType(OtpVerificationScreen));

    expect(find.byType(OtpVerificationScreen), findsOneWidget);
    expect(find.textContaining('Fayda'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Fayda error code is shown as a message, not a step back',
      (tester) async {
    await pickRole(tester, 'Farmer');

    states
        .add(const AuthError(errorCode: 'FAYDA_001', errorMessage: 'refused'));
    await pumpUntilFound(tester, find.byType(SnackBar));

    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
