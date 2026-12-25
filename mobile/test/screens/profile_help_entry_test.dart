import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/security/app_lock_service.dart';
import 'package:wereda_connect/core/security/local_auth_gate.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/help/presentation/screens/help_screen.dart';
import 'package:wereda_connect/screens/profile_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class MockAuthBloc extends Mock implements AuthBloc {}

class MockSecureStorage extends Mock implements FlutterSecureStorage {}

class _NoLockGate implements LocalAuthGate {
  @override
  Future<LocalAuthOutcome> authenticate(String reason) async =>
      LocalAuthOutcome.failed;

  @override
  Future<bool> isAvailable() async => false;
}

AuthAuthenticated _signedIn(UserRole role) => AuthAuthenticated(
      userId: '${role.name}-1',
      tokens: const AuthTokens(
        accessToken: 'a',
        refreshToken: 'r',
        idToken: 'i',
      ),
      role: role,
      userName: 'Abebe',
      phoneNumber: '+251911234567',
      woreda: 'Adama',
    );

/// Help sits in the Profile of every role, in both the phone and the wide
/// (web) layout, and opens the bundled user manual for that role.
void main() {
  late MockAuthBloc bloc;
  late StreamController<AuthState> states;

  setUp(() {
    bloc = MockAuthBloc();
    states = StreamController<AuthState>.broadcast();
    when(() => bloc.stream).thenAnswer((_) => states.stream);
  });

  tearDown(() {
    unawaited(states.close());
  });

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      BlocProvider<AuthBloc>.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: ProfileScreen(
            loadUser: (_) async => null,
            appLockService: AppLockService(
              gate: _NoLockGate(),
              storage: MockSecureStorage(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final entry = find.byKey(const Key('profile_help'));

  const layouts = {
    'phone': Size(400, 3000),
    'wide': Size(1280, 3000),
  };

  // WC-281: the manual describes the full app; Lite hides its entry.
  for (final role in UserRole.values) {
    testWidgets('Lite, ${role.name}: no Help entry', (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      when(() => bloc.state).thenReturn(_signedIn(role));
      await pump(tester, layouts['phone']!);

      expect(entry, findsNothing);
      expect(find.byKey(const Key('profile_delete_account')), findsOneWidget);
    });
  }

  for (final role in UserRole.values) {
    for (final MapEntry(key: layout, value: size) in layouts.entries) {
      testWidgets('${role.name}, $layout layout: Help opens the manual',
          (tester) async {
        when(() => bloc.state).thenReturn(_signedIn(role));
        await pump(tester, size);

        expect(entry, findsOneWidget);

        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await tester.pumpAndSettle();

        final help = tester.widget<HelpScreen>(find.byType(HelpScreen));
        expect(help.role, role);
        // No more "Coming Soon" for Help.
        expect(find.text('Coming Soon'), findsNothing);
      });
    }
  }
}
