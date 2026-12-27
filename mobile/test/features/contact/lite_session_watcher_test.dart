import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';
import 'package:wereda_connect/features/contact/lite_session_watcher.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';

class _MockBlocks extends Mock implements BaseUserBlockRepository {}

AuthAuthenticated _signedIn(String userId) => AuthAuthenticated(
      userId: userId,
      tokens: const AuthTokens(
        accessToken: 'a',
        refreshToken: 'r',
        idToken: 'i',
      ),
      role: UserRole.buyer,
    );

const _contact = RevealedContact(ownerId: 'f', displayName: '', phone: '+2519');

/// WC-281: revealed numbers leave with the session and never reach another
/// user; the block list is read once per session.
void main() {
  late _MockBlocks blocks;
  late RevealedContactStore store;
  late StreamController<AuthState> states;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Environment.debugLiteOverride = true;
    blocks = _MockBlocks();
    when(() => blocks.refresh(any())).thenAnswer((_) async {});
    store = RevealedContactStore(
      storage: const PreferencesRevealedContactStorage(),
    );
    states = StreamController<AuthState>.broadcast();
  });

  tearDown(() async {
    Environment.debugLiteOverride = null;
    await states.close();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('a sign-in drops other users numbers and reads the block list once',
      () async {
    await store.write('buyer-1', 'crop', 'crop-1', _contact);
    await store.write('buyer-2', 'crop', 'crop-1', _contact);
    final sub =
        watchLiteSession(states.stream, blocks: blocks, contacts: store);
    addTearDown(() => sub?.cancel());

    states.add(_signedIn('buyer-2'));
    await settle();
    // The same user again (a token refresh): nothing more.
    states.add(_signedIn('buyer-2'));
    await settle();

    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
    expect(await store.read('buyer-2', 'crop', 'crop-1'), isNotNull);
    verify(() => blocks.refresh('buyer-2')).called(1);
  });

  test('the app starting signed in counts as a sign-in', () async {
    final sub = watchLiteSession(
      states.stream,
      blocks: blocks,
      contacts: store,
      initial: _signedIn('buyer-1'),
    );
    addTearDown(() => sub?.cancel());
    await settle();

    verify(() => blocks.refresh('buyer-1')).called(1);
  });

  for (final (name, ended) in <(String, AuthState)>[
    ('a sign-out or a lapsed session', const AuthUnauthenticated()),
    ('a suspension', const AuthSuspendedSignedOut()),
  ]) {
    test('$name drops the numbers that user revealed', () async {
      await store.write('buyer-1', 'crop', 'crop-1', _contact);
      await store.markDisclaimerSeen('buyer-1');
      final sub =
          watchLiteSession(states.stream, blocks: blocks, contacts: store);
      addTearDown(() => sub?.cancel());

      states.add(_signedIn('buyer-1'));
      await settle();
      // A loading state in between ends nothing.
      states.add(const AuthLoading());
      await settle();
      expect(await store.read('buyer-1', 'crop', 'crop-1'), isNotNull);

      states.add(ended);
      await settle();

      expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
      expect(await store.disclaimerSeen('buyer-1'), isFalse);
    });
  }

  // A session that lapsed while the app was closed (the offline cache past
  // its 48 h): the watcher never saw who was signed in.
  test('a start with nobody signed in drops every number on the device',
      () async {
    await store.write('buyer-1', 'crop', 'crop-1', _contact);
    await store.write('buyer-2', 'trip', 'trip-1', _contact);
    await store.markDisclaimerSeen('buyer-1');
    // Something else in the same storage is left alone.
    (await SharedPreferences.getInstance()).setString('other_key', 'kept');
    final sub = watchLiteSession(
      states.stream,
      blocks: blocks,
      contacts: store,
      initial: const AuthInitial(),
    );
    addTearDown(() => sub?.cancel());

    states.add(const AuthLoading());
    await settle();
    // Not signed out yet: nothing is dropped while the check runs.
    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNotNull);

    states.add(const AuthUnauthenticated());
    await settle();
    await settle();

    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
    expect(await store.read('buyer-2', 'trip', 'trip-1'), isNull);
    expect(await store.disclaimerSeen('buyer-1'), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs
          .getKeys()
          .where((k) => k.startsWith(RevealedContactStore.keyPrefix)),
      isEmpty,
    );
    expect(prefs.getString('other_key'), 'kept');
    verifyNever(() => blocks.refresh(any()));
  });

  test('the app starting signed out drops them as well', () async {
    await store.write('buyer-1', 'crop', 'crop-1', _contact);
    final sub = watchLiteSession(
      states.stream,
      blocks: blocks,
      contacts: store,
      initial: const AuthUnauthenticated(),
    );
    addTearDown(() => sub?.cancel());
    await settle();
    await settle();

    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
  });

  test('a sign-in after a signed-out start keeps what that user reveals',
      () async {
    final sub = watchLiteSession(
      states.stream,
      blocks: blocks,
      contacts: store,
      initial: const AuthUnauthenticated(),
    );
    addTearDown(() => sub?.cancel());
    await settle();

    states.add(_signedIn('buyer-1'));
    await settle();
    await store.write('buyer-1', 'crop', 'crop-1', _contact);
    // A failed step in between is not the end of the session.
    states.add(const AuthLoading());
    await settle();

    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNotNull);
  });

  test('the full app watches nothing', () async {
    Environment.debugLiteOverride = false;
    await store.write('buyer-1', 'crop', 'crop-1', _contact);

    final sub = watchLiteSession(
      states.stream,
      blocks: blocks,
      contacts: store,
      initial: _signedIn('buyer-2'),
    );
    await settle();

    expect(sub, isNull);
    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNotNull);
    verifyNever(() => blocks.refresh(any()));
  });
}
