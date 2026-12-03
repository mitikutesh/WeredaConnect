import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/routing/app_router.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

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
}
