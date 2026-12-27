import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/features/contact/data/contact_reveal_repository.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// WC-281, `specs/contracts/lite-mode.md` section 3: the reveal call, its
/// refusals and the number kept on the device.
void main() {
  late _MockApiClient api;
  late ContactRevealRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // The phone's secure store has no test channel: the preferences one
    // stands in.
    RevealedContactStore.debugStorageOverride =
        const PreferencesRevealedContactStorage();
    addTearDown(() => RevealedContactStore.debugStorageOverride = null);
    api = _MockApiClient();
    repo = ContactRevealRepository(api: api);
  });

  void serverAnswers(Map<String, dynamic> body) {
    when(
      () => api.post<Map<String, dynamic>>(
        '/contact/reveal',
        data: any<dynamic>(named: 'data'),
      ),
    ).thenAnswer((_) async => body);
  }

  void serverThrows(Object error) {
    when(
      () => api.post<Map<String, dynamic>>(
        '/contact/reveal',
        data: any<dynamic>(named: 'data'),
      ),
    ).thenAnswer((_) async => throw error);
  }

  Future<RevealedContact> reveal({String listingId = 'crop-1'}) => repo.reveal(
        userId: 'buyer-1',
        listingType: ContactRevealRepository.cropListing,
        listingId: listingId,
      );

  test('asks the server with the listing and returns its answer', () async {
    serverAnswers({
      'listingType': 'crop',
      'listingId': 'crop-1',
      'ownerId': 'farmer-1',
      'displayName': 'Kedir',
      'phone': '+251911000002',
    });

    final contact = await reveal();

    expect(contact.phone, '+251911000002');
    expect(contact.ownerId, 'farmer-1');
    expect(contact.displayName, 'Kedir');
    final sent = verify(
      () => api.post<Map<String, dynamic>>(
        '/contact/reveal',
        data: captureAny<dynamic>(named: 'data'),
      ),
    ).captured.single;
    expect(sent, {'listingType': 'crop', 'listingId': 'crop-1'});
  });

  test('a revealed number is kept: the second reveal sends nothing', () async {
    serverAnswers({'ownerId': 'farmer-1', 'phone': '+251911000002'});
    await reveal();
    serverThrows(const NetworkException());

    final again = await reveal();

    expect(again.phone, '+251911000002');
    verify(
      () => api.post<Map<String, dynamic>>(
        '/contact/reveal',
        data: any<dynamic>(named: 'data'),
      ),
    ).called(1);
    expect(
      (await repo.cached(
        userId: 'buyer-1',
        listingType: 'crop',
        listingId: 'crop-1',
      ))!
          .phone,
      '+251911000002',
    );
  });

  test('the number is kept per user and per listing', () async {
    serverAnswers({'ownerId': 'farmer-1', 'phone': '+251911000002'});
    await reveal();

    expect(
      await repo.cached(
        userId: 'buyer-2',
        listingType: 'crop',
        listingId: 'crop-1',
      ),
      isNull,
    );
    expect(
      await repo.cached(
        userId: 'buyer-1',
        listingType: 'trip',
        listingId: 'crop-1',
      ),
      isNull,
    );
    expect(
      await repo.cached(
        userId: 'buyer-1',
        listingType: 'crop',
        listingId: 'crop-2',
      ),
      isNull,
    );
  });

  final refusals = <(Object, ContactRevealFailure)>[
    (const NetworkException(), ContactRevealFailure.offline),
    (
      const RateLimitException('slow down', 429, 'CONTACT_RATE_LIMITED'),
      ContactRevealFailure.rateLimited,
    ),
    (
      const AuthException('blocked', 403, 'CONTACT_BLOCKED'),
      ContactRevealFailure.blocked,
    ),
    (
      const AuthException('buyers only', 403, 'CONTACT_FORBIDDEN'),
      ContactRevealFailure.forbidden,
    ),
    (
      const AuthException('held', 403, 'FRAUD_ACCOUNT_HELD'),
      ContactRevealFailure.accountHeld,
    ),
    (
      const NotFoundException('gone', 404, 'CONTACT_NOT_FOUND'),
      ContactRevealFailure.notFound,
    ),
    (const ServerException('later', 503), ContactRevealFailure.unavailable),
    (
      const ServerException('later', 503, 'CONTACT_UNAVAILABLE'),
      ContactRevealFailure.unavailable,
    ),
    (const ServerException('boom', 500), ContactRevealFailure.failed),
    (
      const ValidationException('bad', 400, 'CONTACT_VALIDATION'),
      ContactRevealFailure.failed,
    ),
    // The per-minute limiter, not the daily limit.
    (const RateLimitException('slow down'), ContactRevealFailure.busy),
    (
      const RateLimitException('daily', 429, 'CONTACT_RATE_LIMITED'),
      ContactRevealFailure.rateLimited,
    ),
  ];
  for (final (error, failure) in refusals) {
    test('${error.runtimeType} (${failure.name}) keeps nothing', () async {
      serverThrows(error);

      await expectLater(
        reveal(),
        throwsA(
          isA<ContactRevealException>()
              .having((e) => e.failure, 'failure', failure),
        ),
      );
      expect(
        await repo.cached(
          userId: 'buyer-1',
          listingType: 'crop',
          listingId: 'crop-1',
        ),
        isNull,
      );
    });
  }

  test('an answer with no number is a failure', () async {
    serverAnswers({'ownerId': 'farmer-1', 'phone': ''});

    await expectLater(
      reveal(),
      throwsA(
        isA<ContactRevealException>()
            .having((e) => e.failure, 'failure', ContactRevealFailure.failed),
      ),
    );
  });

  test('the disclaimer is remembered per user', () async {
    expect(await repo.disclaimerSeen('buyer-1'), isFalse);
    await repo.markDisclaimerSeen('buyer-1');
    expect(await repo.disclaimerSeen('buyer-1'), isTrue);
    expect(await repo.disclaimerSeen('buyer-2'), isFalse);
  });

  test('off the web the numbers go to the secure store', () {
    RevealedContactStore.debugStorageOverride = null;
    expect(
      RevealedContactStore.defaultStorage(),
      isA<SecureRevealedContactStorage>(),
    );
  });

  test('the secure store keeps nothing in the preferences', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = RevealedContactStore(
      storage: const SecureRevealedContactStorage(),
    );
    await store.write(
      'buyer-1',
      'crop',
      'crop-1',
      const RevealedContact(ownerId: 'f', displayName: 'K', phone: '+2519'),
    );
    await store.markDisclaimerSeen('buyer-1');

    expect((await store.read('buyer-1', 'crop', 'crop-1'))!.phone, '+2519');
    expect(await store.disclaimerSeen('buyer-1'), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);

    await store.forgetUser('buyer-1');
    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
    expect(await store.disclaimerSeen('buyer-1'), isFalse);
  });

  test('another user signing in drops what the others left', () async {
    final store = RevealedContactStore();
    const contact =
        RevealedContact(ownerId: 'f', displayName: '', phone: '+2519');
    await store.write('buyer-1', 'crop', 'crop-1', contact);
    await store.write('buyer-2', 'trip', 'trip-1', contact);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('something_else', 'kept');

    await store.forgetOthers('buyer-2');

    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
    expect(await store.read('buyer-2', 'trip', 'trip-1'), isNotNull);
    expect(prefs.getString('something_else'), 'kept');
  });

  test('signing out forgets that user only', () async {
    serverAnswers({'ownerId': 'farmer-1', 'phone': '+251911000002'});
    await reveal();
    await repo.markDisclaimerSeen('buyer-1');
    final store = RevealedContactStore();
    await store.write(
      'buyer-2',
      'crop',
      'crop-1',
      const RevealedContact(ownerId: 'f', displayName: '', phone: '+2519'),
    );

    await RevealedContactStore.forgetStoredUser('buyer-1');

    expect(await store.read('buyer-1', 'crop', 'crop-1'), isNull);
    expect(await store.disclaimerSeen('buyer-1'), isFalse);
    expect(await store.read('buyer-2', 'crop', 'crop-1'), isNotNull);
  });
}
