import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/auth/auth_service.dart';
import 'package:wereda_connect/core/auth/models/auth_result.dart';
import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/auth/offline_auth_cache.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';
import 'package:wereda_connect/features/contact/lite_session_watcher.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/dropoff_handoff_store.dart';
import 'package:wereda_connect/features/live_trip/sign_out_forgetter.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';

import '../../helpers/wait_for.dart' as wait;

class _MockAuthService extends Mock implements AuthService {}

class _MockOfflineAuthCache extends Mock implements OfflineAuthCache {}

const _phone = '+251900100002';
const _trucker = 'trucker-1';
const _tokens = AuthTokens(
  accessToken: 'access-1',
  refreshToken: 'refresh-1',
  idToken: 'id-1',
);

final Map<String, String> _storage = {};

/// T-3 review: the kept drop-off handoffs go on an explicit logout and with
/// a deleted account only. A session that lapsed (the 48 h offline window
/// at start, a refresh token the server refused) keeps them: nothing can
/// renew the drop-off code after pickup.
class _MockBlocks extends Mock implements BaseUserBlockRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockAuthService service;
  late _MockOfflineAuthCache cache;
  late MemoryDropoffHandoffStore handoffs;
  late List<String> tracksForgotten;
  late List<String> reputationForgotten;
  late StreamController<void> sessionExpired;

  setUpAll(() {
    registerFallbackValue(UserRole.trucker);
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

  setUp(() async {
    _storage.clear();
    service = _MockAuthService();
    cache = _MockOfflineAuthCache();
    sessionExpired = StreamController<void>.broadcast();
    handoffs = MemoryDropoffHandoffStore();
    tracksForgotten = [];
    reputationForgotten = [];
    await handoffs.keep(
      _trucker,
      'd-1',
      const KeptHandoff(token: 'tok', code: '757555978'),
    );
    when(() => cache.clearCredentials(any())).thenAnswer((_) async {});
    when(() => service.login(phoneNumber: _phone, password: 'Secret123'))
        .thenAnswer(
      (_) async => AuthResult.success(
        _tokens,
        userId: _trucker,
        role: UserRole.trucker,
        userName: 'Dawit',
        woreda: 'Meki',
      ),
    );
    when(
      () => service.logout(
        phoneNumber: any(named: 'phoneNumber'),
        accessToken: any(named: 'accessToken'),
        refreshToken: any(named: 'refreshToken'),
        clearCache: any(named: 'clearCache'),
      ),
    ).thenAnswer((_) async {});
  });

  tearDown(() => sessionExpired.close());

  AuthBloc build() {
    final bloc = AuthBloc(
      authService: service,
      offlineCache: cache,
      sessionExpired: sessionExpired.stream,
      forgetTrackSnapshots: signOutForgetter(
        handoffs,
        forgetTrackSnapshots: (userId) async => tracksForgotten.add(userId),
        forgetReputation: (userId) async => reputationForgotten.add(userId),
      ),
    );
    addTearDown(bloc.close);
    return bloc;
  }

  Future<void> waitFor(AuthBloc bloc, bool Function(AuthState) done) async {
    if (done(bloc.state)) return;
    await bloc.stream.firstWhere(done).timeout(const Duration(seconds: 5));
  }

  Future<AuthBloc> signedIn() async {
    final bloc = build();
    bloc.add(
      const AuthLoginRequested(phoneNumber: _phone, password: 'Secret123'),
    );
    await waitFor(bloc, (s) => s is AuthAuthenticated);
    return bloc;
  }

  test('an explicit logout drops the kept handoffs and the snapshots',
      () async {
    final bloc = await signedIn();

    bloc.add(const AuthLogoutRequested());
    await waitFor(bloc, (s) => s is AuthUnauthenticated);

    expect(await handoffs.read(_trucker, 'd-1'), isNull);
    expect(tracksForgotten, [_trucker]);
    // ESC-31: and the saved own reputation, events and appeal drafts.
    expect(reputationForgotten, [_trucker]);
  });

  test('ESC-31: each store is cleared even when another one fails', () async {
    final forgotten = <String>[];
    final forget = signOutForgetter(
      handoffs,
      forgetTrackSnapshots: (_) async => throw StateError('tracks broken'),
      forgetReputation: (userId) async => forgotten.add(userId),
    );

    await expectLater(forget(_trucker), throwsStateError);

    expect(await handoffs.read(_trucker, 'd-1'), isNull);
    expect(forgotten, [_trucker]);
  });

  test('a logout keeps another trucker\'s handoffs on the same phone',
      () async {
    await handoffs.keep(
      'trucker-2',
      'd-2',
      const KeptHandoff(code: '340404994'),
    );
    final bloc = await signedIn();

    bloc.add(const AuthLogoutRequested());
    await waitFor(bloc, (s) => s is AuthUnauthenticated);

    expect(await handoffs.read(_trucker, 'd-1'), isNull);
    expect((await handoffs.read('trucker-2', 'd-2'))?.code, '340404994');
  });

  test('a refresh token the server refused keeps them', () async {
    final bloc = await signedIn();

    sessionExpired.add(null);
    await waitFor(bloc, (s) => s is AuthUnauthenticated);

    expect(await handoffs.read(_trucker, 'd-1'), isNotNull);
    expect(tracksForgotten, isEmpty);
  });

  test('the 48 h offline window running out at start keeps them', () async {
    // The phone is known, but the offline cache no longer gives tokens.
    _storage['current_user_phone'] = _phone;
    when(() => cache.getCachedTokens(_phone)).thenAnswer((_) async => null);
    final bloc = build();

    bloc.add(const AuthCheckRequested());
    await waitFor(bloc, (s) => s is AuthUnauthenticated);

    expect(await handoffs.read(_trucker, 'd-1'), isNotNull);
    expect(tracksForgotten, isEmpty);
  });

  test(
      'WC-281: the numbers a Lite buyer revealed are dropped too, even '
      'when the reputation clear fails', () async {
    Environment.debugLiteOverride = true;
    addTearDown(() => Environment.debugLiteOverride = null);
    final forgotten = <String>[];
    final forget = signOutForgetter(
      handoffs,
      forgetTrackSnapshots: (_) async {},
      forgetReputation: (_) async => throw StateError('reputation broken'),
      forgetRevealedContacts: (userId) async => forgotten.add(userId),
    );

    await expectLater(forget(_trucker), throwsStateError);

    expect(forgotten, [_trucker]);
  });

  test(
      'WC-281: the blocked users list is dropped too, even when the '
      'revealed numbers clear fails', () async {
    Environment.debugLiteOverride = true;
    addTearDown(() => Environment.debugLiteOverride = null);
    final forgotten = <String>[];
    final forget = signOutForgetter(
      handoffs,
      forgetTrackSnapshots: (_) async {},
      forgetReputation: (_) async {},
      forgetRevealedContacts: (_) async => throw StateError('store broken'),
      forgetBlockedUsers: (userId) async => forgotten.add(userId),
    );

    await expectLater(forget(_trucker), throwsStateError);

    expect(forgotten, [_trucker]);
  });

  test(
      'WC-281: a logout through the AuthBloc wipes the revealed numbers '
      'and the blocked users list from the device', () async {
    Environment.debugLiteOverride = true;
    addTearDown(() => Environment.debugLiteOverride = null);
    SharedPreferences.setMockInitialValues({
      '${BaseUserBlockRepository.keyPrefix}$_trucker': ['user-9'],
      '${BaseUserBlockRepository.keyPrefix}other': ['user-8'],
    });
    RevealedContactStore.debugStorageOverride =
        const PreferencesRevealedContactStorage();
    addTearDown(() => RevealedContactStore.debugStorageOverride = null);
    const contact =
        RevealedContact(ownerId: 'f', displayName: 'K', phone: '+2519');
    final store = RevealedContactStore();
    await store.write(_trucker, 'crop', 'crop-1', contact);
    await store.markDisclaimerSeen(_trucker);
    await store.write('other', 'crop', 'crop-1', contact);
    // The app's own forgetter, with the real contact and block stores.
    final bloc = AuthBloc(
      authService: service,
      offlineCache: cache,
      sessionExpired: sessionExpired.stream,
      forgetTrackSnapshots: signOutForgetter(
        handoffs,
        forgetTrackSnapshots: (_) async {},
        forgetReputation: (_) async {},
      ),
    );
    addTearDown(bloc.close);
    bloc.add(
      const AuthLoginRequested(phoneNumber: _phone, password: 'Secret123'),
    );
    await waitFor(bloc, (s) => s is AuthAuthenticated);

    bloc.add(const AuthLogoutRequested());
    await waitFor(bloc, (s) => s is AuthUnauthenticated);

    expect(await store.read(_trucker, 'crop', 'crop-1'), isNull);
    expect(await store.disclaimerSeen(_trucker), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('${BaseUserBlockRepository.keyPrefix}$_trucker'),
      isNull,
    );
    // Another user of the same phone keeps theirs.
    expect(await store.read('other', 'crop', 'crop-1'), isNotNull);
    expect(
      prefs.getStringList('${BaseUserBlockRepository.keyPrefix}other'),
      ['user-8'],
    );
  });

  test(
      'the full app clears what it always did: neither the revealed '
      'numbers nor the blocked users list is touched', () async {
    Environment.debugLiteOverride = false;
    addTearDown(() => Environment.debugLiteOverride = null);
    final contactsForgotten = <String>[];
    final blocksForgotten = <String>[];
    final forget = signOutForgetter(
      handoffs,
      forgetTrackSnapshots: (userId) async => tracksForgotten.add(userId),
      forgetReputation: (userId) async => reputationForgotten.add(userId),
      forgetRevealedContacts: (userId) async => contactsForgotten.add(userId),
      forgetBlockedUsers: (userId) async => blocksForgotten.add(userId),
    );

    await forget(_trucker);

    expect(tracksForgotten, [_trucker]);
    expect(await handoffs.read(_trucker, 'd-1'), isNull);
    expect(reputationForgotten, [_trucker]);
    expect(contactsForgotten, isEmpty);
    expect(blocksForgotten, isEmpty);
  });

  test('Lite clears all five stores', () async {
    Environment.debugLiteOverride = true;
    addTearDown(() => Environment.debugLiteOverride = null);
    final contactsForgotten = <String>[];
    final blocksForgotten = <String>[];
    final forget = signOutForgetter(
      handoffs,
      forgetTrackSnapshots: (userId) async => tracksForgotten.add(userId),
      forgetReputation: (userId) async => reputationForgotten.add(userId),
      forgetRevealedContacts: (userId) async => contactsForgotten.add(userId),
      forgetBlockedUsers: (userId) async => blocksForgotten.add(userId),
    );

    await forget(_trucker);

    expect(tracksForgotten, [_trucker]);
    expect(await handoffs.read(_trucker, 'd-1'), isNull);
    expect(reputationForgotten, [_trucker]);
    expect(contactsForgotten, [_trucker]);
    expect(blocksForgotten, [_trucker]);
  });

  // Web keeps the numbers in the browser's storage (the preferences) and
  // has the same session watcher as the phone.
  group('WC-281: the Lite session watcher on the AuthBloc (web storage)', () {
    const contact =
        RevealedContact(ownerId: 'f', displayName: 'K', phone: '+2519');
    late RevealedContactStore store;
    late _MockBlocks blocks;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      Environment.debugLiteOverride = true;
      store = RevealedContactStore(
        storage: const PreferencesRevealedContactStorage(),
      );
      blocks = _MockBlocks();
      when(() => blocks.refresh(any())).thenAnswer((_) async {});
    });

    tearDown(() => Environment.debugLiteOverride = null);

    Future<AuthBloc> watched() async {
      final bloc = build();
      final sub = watchLiteSession(
        bloc.stream,
        blocks: blocks,
        contacts: store,
        initial: bloc.state,
      );
      addTearDown(() => sub?.cancel());
      bloc.add(
        const AuthLoginRequested(phoneNumber: _phone, password: 'Secret123'),
      );
      await waitFor(bloc, (s) => s is AuthAuthenticated);
      return bloc;
    }

    Future<void> gone() => wait.waitFor(
          () async => await store.read(_trucker, 'crop', 'crop-1') == null,
        );

    test('a sign-in drops what another user left and reads the block list',
        () async {
      await store.write('someone-else', 'crop', 'crop-1', contact);

      await watched();
      await wait.waitFor(
        () async => await store.read('someone-else', 'crop', 'crop-1') == null,
      );

      expect(await store.read('someone-else', 'crop', 'crop-1'), isNull);
      verify(() => blocks.refresh(_trucker)).called(1);
    });

    test('a logout drops the numbers that user revealed', () async {
      final bloc = await watched();
      await store.write(_trucker, 'crop', 'crop-1', contact);

      bloc.add(const AuthLogoutRequested());
      await waitFor(bloc, (s) => s is AuthUnauthenticated);
      await gone();

      expect(await store.read(_trucker, 'crop', 'crop-1'), isNull);
    });

    test('a session the server ended drops them too', () async {
      final bloc = await watched();
      await store.write(_trucker, 'crop', 'crop-1', contact);

      sessionExpired.add(null);
      await waitFor(bloc, (s) => s is AuthUnauthenticated);
      await gone();

      expect(await store.read(_trucker, 'crop', 'crop-1'), isNull);
      // A lapsed session still keeps the trucker's drop-off handoff.
      expect(await handoffs.read(_trucker, 'd-1'), isNotNull);
    });
  });

  test('a failing snapshot clear still drops the handoffs', () async {
    final forget = signOutForgetter(
      handoffs,
      forgetTrackSnapshots: (_) async => throw StateError('prefs'),
    );

    await expectLater(forget(_trucker), throwsStateError);

    expect(await handoffs.read(_trucker, 'd-1'), isNull);
  });
}
