import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/screens/forgot_password_screen.dart';
import 'package:wereda_connect/features/auth/screens/reset_password_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

/// FUP-687: the sent reset code puts the reset screen in the place of this
/// one, and only of this one. Closed by Back while the code was sent, it
/// must not replace the screen under it (the phone's sign-in).
void main() {
  late _MockAuthBloc auth;
  late StreamController<AuthState> states;
  late NavigatorState navigator;

  setUp(() {
    auth = _MockAuthBloc();
    states = StreamController<AuthState>.broadcast();
    when(() => auth.state).thenReturn(const AuthUnauthenticated());
    when(() => auth.stream).thenAnswer((_) => states.stream);
  });

  tearDown(() => states.close());

  Future<void> openOverSignIn(WidgetTester tester) async {
    await tester.pumpWidget(
      BlocProvider<AuthBloc>.value(
        value: auth,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) {
              navigator = Navigator.of(context);
              return const Scaffold(body: Text('sign in'));
            },
          ),
        ),
      ),
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const ForgotPasswordScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
  }

  const sent = AuthPasswordResetCodeSent(phoneNumber: '+251911234567');

  testWidgets('code sent: the reset screen takes its place', (tester) async {
    await openOverSignIn(tester);

    states.add(sent);
    await tester.pumpAndSettle();

    expect(find.byType(ForgotPasswordScreen), findsNothing);
    expect(find.byType(ResetPasswordScreen), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('sign in'), findsOneWidget);
  });

  testWidgets('closed by Back while the code was sent: sign-in stays',
      (tester) async {
    await openOverSignIn(tester);

    navigator.pop();
    await tester.pump();
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    states.add(sent);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(ResetPasswordScreen), findsNothing);
    expect(find.text('sign in'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
  });
}
