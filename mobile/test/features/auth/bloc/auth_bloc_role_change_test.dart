import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/auth_service.dart';
import 'package:wereda_connect/core/auth/models/auth_result.dart';
import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/auth/offline_auth_cache.dart';
import 'package:wereda_connect/core/auth/session_signals.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';

import '../../../helpers/wait_for.dart';

class MockAuthService extends Mock implements AuthService {}

class MockOfflineAuthCache extends Mock implements OfflineAuthCache {}

const _phone = '+251911234567';
const _userId = 'user-001';

/// An ID token whose payload carries [sub] and, when given, `custom:role`.
String _idToken({String sub = _userId, String? role}) {
  String part(Map<String, Object?> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.'
      '${part({'sub': sub, if (role != null) 'custom:role': role})}.sig';
}

AuthTokens _tokens(String idToken, {String tag = '1'}) => AuthTokens(
      accessToken: 'access-$tag',
      refreshToken: 'refresh-$tag',
      idToken: idToken,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );

User _cachedUser(UserRole role) => User()
  ..userId = _userId
  ..phoneNumber = _phone
  ..name = 'Abebe Kebede'
  ..role = role
  ..woreda = 'Jimma'
  ..createdAt = DateTime.utc(2026)
  ..updatedAt = DateTime.utc(2026)
  ..version = 1;

final Map<String, String> _storage = {};

/// FUP-608: after an admin `change_role` the app takes the role of the
/// current ID token (`custom:role`) on session restore, on a token refresh
/// and on a step-up, and caches it for the next offline restore. A token
/// that cannot be read keeps the cached role.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockAuthService service;
  late MockOfflineAuthCache cache;
  late SessionSignals signals;

  setUpAll(() {
    registerFallbackValue(UserRole.farmer);
    registerFallbackValue(
      const AuthTokens(accessToken: '', refreshToken: '', idToken: ''),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async {
        final args = (call.arguments as Map?)?.cast<dynamic, dynamic>();
        switch (call.method) {
          case 'write':
            final value = args!['value'] as String?;
            if (value != null) _storage[args['key'] as String] = value;
            return null;
          case 'read':
            return _storage[args!['key'] as String];
          case 'delete':
            _storage.remove(args!['key'] as String);
            return null;
          default:
            return null;
        }
      },
    );
  });

  setUp(() {
    _storage.clear();
    service = MockAuthService();
    cache = MockOfflineAuthCache();
    signals = SessionSignals.forTesting();
    when(
      () => cache.updateRole(
        userId: any(named: 'userId'),
        phoneNumber: any(named: 'phoneNumber'),
        role: any(named: 'role'),
      ),
    ).thenAnswer((_) async {});
    when(() => cache.updateTokens(any(), any())).thenAnswer((_) async {});
  });

  AuthBloc build() => AuthBloc(
        authService: service,
        offlineCache: cache,
        sessionSignals: signals,
      );

  void verifyRoleCached(UserRole role) => verify(
        () => cache.updateRole(
          userId: _userId,
          phoneNumber: _phone,
          role: role,
        ),
      ).called(1);

  void verifyNoRoleCached() => verifyNever(
        () => cache.updateRole(
          userId: any(named: 'userId'),
          phoneNumber: any(named: 'phoneNumber'),
          role: any(named: 'role'),
        ),
      );

  /// A bloc restored from the cache: [cachedRole] on the cached user, the
  /// stored session's ID token [idToken].
  Future<AuthBloc> restored({
    required UserRole cachedRole,
    required String idToken,
  }) async {
    _storage['current_user_phone'] = _phone;
    when(() => cache.getCachedTokens(_phone))
        .thenAnswer((_) async => _tokens(idToken));
    when(() => cache.getCachedUser(_phone))
        .thenAnswer((_) async => _cachedUser(cachedRole));
    final bloc = build();
    addTearDown(bloc.close);
    bloc.add(const AuthCheckRequested());
    await waitForOrFail(() => bloc.state is AuthAuthenticated);
    return bloc;
  }

  /// The states [bloc] emits after a token refresh raises [tokens], up to
  /// and including the emission of a later profile event (the bloc handles
  /// events in order, so that emission closes the window).
  Future<List<AuthState>> afterRefresh(
    AuthBloc bloc,
    AuthTokens tokens,
  ) async {
    final states = <AuthState>[];
    final sub = bloc.stream.listen(states.add);
    addTearDown(sub.cancel);
    signals.tokensRefreshed(tokens);
    // Let the broadcast stream hand the tokens to the bloc first.
    await Future<void>.delayed(Duration.zero);
    bloc.add(
      const AuthProfileChanged(
        userId: _userId,
        userName: 'Marker',
        woreda: 'Jimma',
      ),
    );
    await waitForOrFail(
      () => states.any(
        (s) => s is AuthAuthenticated && s.userName == 'Marker',
      ),
    );
    return states;
  }

  group('jwtRole', () {
    test('reads custom:role, any case', () {
      expect(jwtRole(_idToken(role: 'trucker')), UserRole.trucker);
      expect(jwtRole(_idToken(role: 'Buyer')), UserRole.buyer);
    });

    test('null for no claim, an unknown role or an unreadable token', () {
      expect(jwtRole(_idToken()), isNull);
      expect(jwtRole(_idToken(role: 'admin')), isNull);
      expect(jwtRole('fake-id-token'), isNull);
      expect(jwtRole('a.%%%.c'), isNull);
    });
  });

  group('Session restore', () {
    for (final (from, to) in const [
      (UserRole.farmer, UserRole.trucker),
      (UserRole.farmer, UserRole.buyer),
      (UserRole.trucker, UserRole.farmer),
      (UserRole.trucker, UserRole.buyer),
      (UserRole.buyer, UserRole.farmer),
      (UserRole.buyer, UserRole.trucker),
    ]) {
      test(
          'a cached ${from.name} whose stored ID token says ${to.name} '
          'restores as ${to.name} and caches it', () async {
        final bloc = await restored(
          cachedRole: from,
          idToken: _idToken(role: to.name),
        );

        final session = bloc.state as AuthAuthenticated;
        expect(session.role, to);
        expect(session.isRestoredSession, isTrue);
        verifyRoleCached(to);
      });
    }

    test('the same role restores without a cache write', () async {
      final bloc = await restored(
        cachedRole: UserRole.trucker,
        idToken: _idToken(role: 'trucker'),
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.trucker);
      verifyNoRoleCached();
    });

    test('a token that cannot be read keeps the cached role', () async {
      final bloc = await restored(
        cachedRole: UserRole.buyer,
        idToken: 'fake-id-token',
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.buyer);
      verifyNoRoleCached();
    });

    test('a failed cache write still restores with the token role', () async {
      when(
        () => cache.updateRole(
          userId: any(named: 'userId'),
          phoneNumber: any(named: 'phoneNumber'),
          role: any(named: 'role'),
        ),
      ).thenThrow(StateError('isar closed'));

      final bloc = await restored(
        cachedRole: UserRole.farmer,
        idToken: _idToken(role: 'buyer'),
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.buyer);
    });
  });

  group('Token refresh (SessionSignals.tokensRefreshed)', () {
    test('a new role takes the session and its tokens, and is cached',
        () async {
      final bloc = await restored(
        cachedRole: UserRole.farmer,
        idToken: _idToken(role: 'farmer'),
      );
      final before = bloc.state as AuthAuthenticated;
      final refreshed = _tokens(_idToken(role: 'buyer'), tag: '2');

      final states = await afterRefresh(bloc, refreshed);

      final changed = states.first as AuthAuthenticated;
      expect(changed.role, UserRole.buyer);
      expect(changed.tokens, refreshed);
      expect(changed.userId, before.userId);
      expect(changed.userName, before.userName);
      expect(changed.phoneNumber, before.phoneNumber);
      expect(changed.woreda, before.woreda);
      expect(isRoleChangeOf(before, changed), isTrue);
      expect((bloc.state as AuthAuthenticated).role, UserRole.buyer);
      verifyRoleCached(UserRole.buyer);
    });

    test('the same role emits nothing (an hourly refresh rebuilds nothing)',
        () async {
      final bloc = await restored(
        cachedRole: UserRole.trucker,
        idToken: _idToken(role: 'trucker'),
      );

      final states = await afterRefresh(
        bloc,
        _tokens(_idToken(role: 'trucker'), tag: '2'),
      );

      expect(states, hasLength(1), reason: 'only the profile marker');
      expect((bloc.state as AuthAuthenticated).role, UserRole.trucker);
      verifyNoRoleCached();
    });

    test('a token with no readable role changes nothing', () async {
      final bloc = await restored(
        cachedRole: UserRole.farmer,
        idToken: _idToken(role: 'farmer'),
      );

      final states = await afterRefresh(bloc, _tokens(_idToken(), tag: '2'));

      expect(states, hasLength(1));
      expect((bloc.state as AuthAuthenticated).role, UserRole.farmer);
      verifyNoRoleCached();
    });

    test("another account's tokens change nothing", () async {
      final bloc = await restored(
        cachedRole: UserRole.farmer,
        idToken: _idToken(role: 'farmer'),
      );

      final states = await afterRefresh(
        bloc,
        _tokens(_idToken(sub: 'user-002', role: 'buyer'), tag: '2'),
      );

      expect(states, hasLength(1));
      expect((bloc.state as AuthAuthenticated).role, UserRole.farmer);
      verifyNoRoleCached();
    });

    test('signed out, a late refresh changes nothing', () async {
      final bloc = build();
      addTearDown(bloc.close);
      final states = <AuthState>[];
      final sub = bloc.stream.listen(states.add);
      addTearDown(sub.cancel);

      signals.tokensRefreshed(_tokens(_idToken(role: 'buyer'), tag: '2'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AuthCheckRequested());
      await waitForOrFail(() => bloc.state is AuthUnauthenticated);

      expect(states.whereType<AuthAuthenticated>(), isEmpty);
      verifyNoRoleCached();
    });

    test('a closed bloc no longer listens', () async {
      final bloc = build();
      await bloc.close();

      // Would throw "Cannot add new events after calling close" if the
      // subscription outlived the bloc.
      signals.tokensRefreshed(_tokens(_idToken(role: 'buyer'), tag: '2'));
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('AuthRefreshTokenRequested', () {
    test('takes the refreshed ID token role and caches it', () async {
      final bloc = await restored(
        cachedRole: UserRole.trucker,
        idToken: _idToken(role: 'trucker'),
      );
      final refreshed = _tokens(_idToken(role: 'farmer'), tag: '2');
      when(() => service.refreshToken(any()))
          .thenAnswer((_) async => AuthResult.success(refreshed));

      bloc.add(const AuthRefreshTokenRequested(refreshToken: 'refresh-1'));
      await waitForOrFail(
        () => (bloc.state as AuthAuthenticated).tokens == refreshed,
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.farmer);
      verifyRoleCached(UserRole.farmer);
    });

    test('an unreadable refreshed token keeps the role', () async {
      final bloc = await restored(
        cachedRole: UserRole.trucker,
        idToken: _idToken(role: 'trucker'),
      );
      final refreshed = _tokens('opaque', tag: '2');
      when(() => service.refreshToken(any()))
          .thenAnswer((_) async => AuthResult.success(refreshed));

      bloc.add(const AuthRefreshTokenRequested(refreshToken: 'refresh-1'));
      await waitForOrFail(
        () => (bloc.state as AuthAuthenticated).tokens == refreshed,
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.trucker);
      verifyNoRoleCached();
    });
  });

  group('Step-up', () {
    test('the step-up token role takes the session', () async {
      final bloc = await restored(
        cachedRole: UserRole.buyer,
        idToken: _idToken(role: 'buyer'),
      );
      final fresh = _tokens(_idToken(role: 'trucker'), tag: '2');

      bloc.add(AuthStepUpSucceeded(tokens: fresh));
      await waitForOrFail(
        () => (bloc.state as AuthAuthenticated).tokens == fresh,
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.trucker);
    });

    test('an unreadable step-up token keeps the role', () async {
      final bloc = await restored(
        cachedRole: UserRole.buyer,
        idToken: _idToken(role: 'buyer'),
      );
      final fresh = _tokens('opaque', tag: '2');

      bloc.add(AuthStepUpSucceeded(tokens: fresh));
      await waitForOrFail(
        () => (bloc.state as AuthAuthenticated).tokens == fresh,
      );

      expect((bloc.state as AuthAuthenticated).role, UserRole.buyer);
    });
  });

  group('isRoleChangeOf', () {
    AuthAuthenticated session(UserRole role, {String userId = _userId}) =>
        AuthAuthenticated(
          userId: userId,
          tokens: _tokens('t'),
          role: role,
        );

    test('the same account with another role', () {
      expect(
        isRoleChangeOf(session(UserRole.farmer), session(UserRole.buyer)),
        isTrue,
      );
    });

    test('never a sign-in, a sign-out, the same role or another account', () {
      expect(isRoleChangeOf(null, session(UserRole.buyer)), isFalse);
      expect(
        isRoleChangeOf(const AuthUnauthenticated(), session(UserRole.buyer)),
        isFalse,
      );
      expect(
        isRoleChangeOf(session(UserRole.buyer), const AuthUnauthenticated()),
        isFalse,
      );
      expect(
        isRoleChangeOf(session(UserRole.buyer), session(UserRole.buyer)),
        isFalse,
      );
      expect(
        isRoleChangeOf(
          session(UserRole.farmer),
          session(UserRole.buyer, userId: 'user-002'),
        ),
        isFalse,
      );
    });
  });
}
