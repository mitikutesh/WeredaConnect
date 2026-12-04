import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_result.dart';
import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/routing/app_router.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/widgets/step_up_dialog.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/layout/adaptive_shell.dart';
import 'package:wereda_connect/shared/navigation/role_navigation.dart';

import '../../helpers/self_closing_after_await.dart';
import '../../helpers/self_closing_on_answer.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _FakeAuthEvent extends Fake implements AuthEvent {}

const _tokens = AuthTokens(accessToken: 'a', refreshToken: 'r', idToken: 'i');

AuthAuthenticated _session(UserRole role, {String userId = 'u-1'}) =>
    AuthAuthenticated(userId: userId, tokens: _tokens, role: role);

/// Records each mount.
class _Mounted extends StatefulWidget {
  final List<String> mounts;

  const _Mounted(this.mounts);

  @override
  State<_Mounted> createState() => _MountedState();
}

class _MountedState extends State<_Mounted> {
  @override
  void initState() {
    super.initState();
    widget.mounts.add('mounted');
  }

  @override
  Widget build(BuildContext context) => const Text('page');
}

const _roleChanges = [
  (UserRole.farmer, UserRole.trucker),
  (UserRole.farmer, UserRole.buyer),
  (UserRole.trucker, UserRole.farmer),
  (UserRole.trucker, UserRole.buyer),
  (UserRole.buyer, UserRole.farmer),
  (UserRole.buyer, UserRole.trucker),
];

/// FUP-608: on web an admin role change (through a token refresh) closes
/// the old role's pushed screens and dialogs, the redirect sends a page the
/// new role may not open to its landing, and a page it may open mounts
/// afresh, so no screen of the old role keeps its state or loads again.
void main() {
  late _MockAuthBloc auth;
  late StreamController<AuthState> states;

  setUp(() {
    auth = _MockAuthBloc();
    states = StreamController<AuthState>.broadcast();
    when(() => auth.stream).thenAnswer((_) => states.stream);
  });

  tearDown(() => states.close());

  group('WebAuthRefreshNotifier', () {
    /// How often a role change was reported for [emitted] (the first is the
    /// state at start).
    Future<int> roleChanges(List<AuthState> emitted) async {
      when(() => auth.state).thenReturn(emitted.first);
      var changes = 0;
      var notified = 0;
      final notifier =
          WebAuthRefreshNotifier(auth, onRoleChanged: () => changes++)
            ..addListener(() => notified++);
      addTearDown(notifier.dispose);
      for (final state in emitted.skip(1)) {
        when(() => auth.state).thenReturn(state);
        states.add(state);
        await Future<void>.delayed(Duration.zero);
      }
      expect(notified, emitted.length - 1, reason: 'GoRouter hears each');
      return changes;
    }

    for (final (from, to) in _roleChanges) {
      test('${from.name} to ${to.name} is a role change', () async {
        expect(await roleChanges([_session(from), _session(to)]), 1);
      });
    }

    test('an AuthLoading in between still counts', () async {
      expect(
        await roleChanges([
          _session(UserRole.farmer),
          const AuthLoading(),
          _session(UserRole.buyer),
        ]),
        1,
      );
    });

    test('never the same role, a sign-out and in, or another account',
        () async {
      expect(
        await roleChanges([
          _session(UserRole.farmer),
          _session(UserRole.farmer),
        ]),
        0,
      );
      expect(
        await roleChanges([
          _session(UserRole.farmer),
          const AuthUnauthenticated(),
          _session(UserRole.buyer),
        ]),
        0,
      );
      expect(
        await roleChanges([
          _session(UserRole.farmer),
          _session(UserRole.buyer, userId: 'u-2'),
        ]),
        0,
      );
      expect(
        await roleChanges([
          const AuthUnauthenticated(),
          _session(UserRole.buyer),
        ]),
        0,
      );
    });
  });

  testWidgets('closeOverPages closes pushed screens and dialogs, not pages',
      (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          pageBuilder: (context, state) =>
              webPageFor(state, const Scaffold(body: Text('the page'))),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final navigator = router.routerDelegate.navigatorKey.currentState!;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('pushed')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      showDialog<void>(
        context: navigator.context,
        builder: (_) => const AlertDialog(content: Text('dialog')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsOneWidget);

    closeOverPages([null, navigator]);
    await tester.pumpAndSettle();

    expect(find.text('dialog'), findsNothing);
    expect(find.text('pushed'), findsNothing);
    expect(find.text('the page'), findsOneWidget);
  });

  group('RoleScopedPage', () {
    late List<String> mounts;

    setUp(() => mounts = []);

    Future<void> pumpPage(
      WidgetTester tester,
      AuthState initial, {
      String location = '/profile',
    }) async {
      when(() => auth.state).thenReturn(initial);
      await tester.pumpWidget(
        BlocProvider<AuthBloc>.value(
          value: auth,
          child: MaterialApp(
            home: RoleScopedPage(location: location, child: _Mounted(mounts)),
          ),
        ),
      );
    }

    Future<void> emit(WidgetTester tester, AuthState state) async {
      when(() => auth.state).thenReturn(state);
      states.add(state);
      await tester.pumpAndSettle();
    }

    for (final (from, to) in _roleChanges) {
      testWidgets(
          '${from.name} to ${to.name}: a page both may open mounts afresh',
          (tester) async {
        await pumpPage(tester, _session(from));
        expect(mounts, hasLength(1));

        await emit(tester, _session(to));

        expect(mounts, hasLength(2));
      });
    }

    testWidgets('each further role change mounts it again', (tester) async {
      await pumpPage(tester, _session(UserRole.trucker), location: '/');
      await emit(tester, _session(UserRole.farmer));
      await emit(tester, _session(UserRole.trucker));

      expect(mounts, hasLength(3));
    });

    testWidgets(
        'a page the new role may not open is not mounted again (it is '
        'leaving)', (tester) async {
      await pumpPage(tester, _session(UserRole.farmer), location: '/my-crops');

      await emit(tester, _session(UserRole.buyer));

      expect(mounts, hasLength(1));
    });

    testWidgets('a sign-in, a sign-out or the same role keeps it',
        (tester) async {
      await pumpPage(tester, const AuthUnauthenticated());
      await emit(tester, _session(UserRole.farmer));
      await emit(tester, _session(UserRole.farmer));
      await emit(tester, const AuthLoading());
      await emit(tester, const AuthUnauthenticated());

      expect(mounts, hasLength(1));
    });
  });

  /// Pumps a router wired as createWebRouter wires it (webRouterRefresh, the
  /// shell observer, the redirect, RoleScopedPage) at [location]; each tab
  /// route and `/profile` shows [page] for its path. The signed-in state is
  /// what `auth.state` answers.
  Future<void> pumpWebRouter(
    WidgetTester tester, {
    required String location,
    required Widget Function(String path) page,
  }) async {
    final pushedRoutes = ShellPushedRoutesObserver();
    late final GoRouter router;
    final refresh = webRouterRefresh(auth, pushedRoutes, () => router);
    addTearDown(refresh.dispose);
    router = GoRouter(
      initialLocation: location,
      refreshListenable: refresh,
      redirect: (context, state) =>
          webRedirect(auth.state, state.matchedLocation),
      routes: [
        ShellRoute(
          observers: [pushedRoutes],
          pageBuilder: (context, state, child) =>
              webPageFor(state, Scaffold(body: child)),
          routes: [
            for (final path in {
              for (final tab in RoleTab.values) tab.route,
              '/profile',
            })
              GoRoute(
                path: path,
                pageBuilder: (context, state) => webPageFor(
                  state,
                  RoleScopedPage(
                    location: state.matchedLocation,
                    child: page(path),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider<AuthBloc>.value(
        value: auth,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // A password step-up within the ID token's life after a change_role gets
  // a token of the new role. The role change closes the step-up dialog while
  // it waits for the bloc; the dialog must then not pop a page (go_router
  // asserts on popping its last page).
  group('a step-up that brings another role', () {
    setUpAll(() => registerFallbackValue(_FakeAuthEvent()));

    const fresh =
        AuthTokens(accessToken: 'a2', refreshToken: 'r2', idToken: 'i2');

    AuthAuthenticated signedIn(UserRole role, AuthTokens tokens) =>
        AuthAuthenticated(
          userId: 'u-1',
          tokens: tokens,
          role: role,
          phoneNumber: '+251911234567',
        );

    /// Signs in as [from] at [location], steps up into a token of [to], and
    /// returns what the step-up answered.
    Future<bool?> stepUp(
      WidgetTester tester, {
      required UserRole from,
      required UserRole to,
      required String location,
    }) async {
      when(() => auth.state).thenReturn(signedIn(from, _tokens));
      when(() => auth.add(any())).thenAnswer((invocation) {
        final event = invocation.positionalArguments.first;
        if (event is AuthStepUpSucceeded) {
          final next = signedIn(to, event.tokens);
          when(() => auth.state).thenReturn(next);
          scheduleMicrotask(() => states.add(next));
        }
      });
      bool? outcome;
      await pumpWebRouter(
        tester,
        location: location,
        page: (path) => Builder(
          builder: (context) => TextButton(
            onPressed: () async => outcome = await showStepUpDialog(
              context,
              securityEvents: SecurityEvents.forTesting(),
              authenticate: (_, __) async =>
                  AuthResult.success(fresh, userId: 'u-1'),
            ),
            child: Text('page $path'),
          ),
        ),
      );

      await tester.tap(find.text('page $location'));
      // The focused password field's cursor blinks for ever.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(
        find.byKey(const Key('step_up_password_field')),
        'Secret123',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('step_up_confirm_button')));
      await tester.pumpAndSettle();
      return outcome;
    }

    for (final (from, to) in _roleChanges) {
      testWidgets('${from.name} to ${to.name} on /profile: the page survives',
          (tester) async {
        final outcome = await stepUp(
          tester,
          from: from,
          to: to,
          location: '/profile',
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('step_up_password_field')), findsNothing);
        expect(find.text('page /profile'), findsOneWidget);
        // Closed by the role change, not confirmed.
        expect(outcome, isFalse);
      });
    }

    testWidgets(
        'farmer to buyer on My crops: the dialog closes and the buyer lands '
        'on its first tab', (tester) async {
      await stepUp(
        tester,
        from: UserRole.farmer,
        to: UserRole.buyer,
        location: RoleTab.myCrops.route,
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('step_up_password_field')), findsNothing);
      expect(find.text('page ${RoleTab.myCrops.route}'), findsNothing);
      expect(
        find.text('page ${landingRouteForRole(UserRole.buyer)}'),
        findsOneWidget,
      );
    });
  });

  // FUP-624: a sheet or dialog that closes itself after an await, closed by
  // the role change during it (closeOverPages), must not pop the page under
  // it when its answer comes during its closing animation.
  group('a sheet or dialog that closes itself after its await', () {
    for (final (from, to) in _roleChanges) {
      testWidgets('${from.name} to ${to.name} on /profile: the page survives',
          (tester) async {
        final closing = SelfClosingAfterAwait(from);
        when(() => auth.state).thenReturn(_session(from));
        await pumpWebRouter(
          tester,
          location: '/profile',
          page: (path) => Column(
            children: [Text('page $path'), closing.opener('open')],
          ),
        );
        await closing.openAndSend(tester, 'open');

        // The role change closes it; its answer comes while it animates.
        when(() => auth.state).thenReturn(_session(to));
        states.add(_session(to));
        await tester.pump();
        expect(closing.shown, findsOneWidget);
        closing.answer();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(closing.shown, findsNothing);
        expect(find.text('page /profile'), findsOneWidget);
      });
    }
  });

  // FUP-687: a screen that closes itself, or puts another in its place,
  // from a bloc listener on its answer, closed by the role change while the
  // answer is under way (closeOverPages), must neither pop the page under
  // it nor put a screen of the old role in the page's place.
  group('a screen that closes itself on its answer', () {
    for (final (from, to) in _roleChanges) {
      testWidgets('${from.name} to ${to.name} on /profile: the page survives',
          (tester) async {
        final closing = SelfClosingOnAnswer(from);
        when(() => auth.state).thenReturn(_session(from));
        await pumpWebRouter(
          tester,
          location: '/profile',
          page: (path) => Column(
            children: [Text('page $path'), closing.opener('open')],
          ),
        );
        await closing.open(tester, 'open');

        // The role change closes it; its answer comes while it animates.
        when(() => auth.state).thenReturn(_session(to));
        states.add(_session(to));
        await tester.pump();
        expect(closing.shown, findsOneWidget);
        closing.answer();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(closing.shown, findsNothing);
        expect(closing.replacement, findsNothing);
        expect(find.text('page /profile'), findsOneWidget);
      });
    }
  });
}
