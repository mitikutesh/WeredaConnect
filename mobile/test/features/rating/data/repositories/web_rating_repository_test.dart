import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/features/rating/data/repositories/web_rating_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// ESC-12: a /sync conflict is a failure on web; for a rating it means the
/// server already holds it (one per order and ratee).
void main() {
  late _MockApiClient api;
  late WebRatingRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _MockApiClient();
    repository = WebRatingRepository(api: api);
  });

  void answerSync(Map<String, dynamic> result) {
    when(
      () => api.post<Map<String, dynamic>>(
        '/sync',
        data: any<dynamic>(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => {
        'results': [result],
      },
    );
  }

  Future<void> rate() => repository.createRating(
        orderId: 'order-1',
        raterId: 'buyer-1',
        rateeId: 'farmer-1',
        rateeRole: 'farmer',
        stars: 5,
      );

  test('a conflict means it is already rated', () async {
    answerSync({
      'status': 'conflict',
      'serverVersion': 1,
      'message': 'Rating already exists.',
    });

    await expectLater(rate(), throwsA(isA<AlreadyRatedException>()));
    expect(
      mapErrorToCode(const AlreadyRatedException()),
      AppErrorCode.alreadyRated,
    );
  });

  // SIM-28: the rating key is fixed per order and ratee, so a second rating
  // with other stars reuses it and the server refuses the new payload.
  test('a reused key refusal means it is already rated', () async {
    answerSync({
      'status': 'error',
      'message': 'SYNC_VALIDATION: idempotency key already used for a '
          'different operation payload; send this change with a new '
          'idempotency key.',
    });

    await expectLater(rate(), throwsA(isA<AlreadyRatedException>()));
  });

  test('another SYNC_VALIDATION refusal is not taken for already rated',
      () async {
    answerSync({
      'status': 'error',
      'message': 'SYNC_VALIDATION: The rated user has deleted their account.',
    });

    await expectLater(rate(), throwsA(isA<SyncRejectedException>()));
  });

  test('a refusal still throws the server rejection', () async {
    answerSync({
      'status': 'error',
      'message': 'RATING_VALIDATION: stars must be 1 to 5.',
    });

    await expectLater(rate(), throwsA(isA<SyncRejectedException>()));
  });

  test('a success returns the rating', () async {
    answerSync({'status': 'success', 'serverVersion': 1});

    await expectLater(rate(), completes);
  });

  // WC-281: a Lite farmer's read of the rating they gave a buyer was
  // refused (403), so "Rate buyer" came back after every rating.
  group('hasRated when the read is refused', () {
    void refuseReads() {
      when(() => api.get<Map<String, dynamic>>(any())).thenThrow(
        const AuthException(
          'You can only read your own ratings.',
          403,
          'RATING_FORBIDDEN',
        ),
      );
    }

    Future<bool> rated() =>
        repository.hasRated(orderId: 'order-1', rateeId: 'buyer-1');

    Future<void> rateBuyer() => repository.createRating(
          orderId: 'order-1',
          raterId: 'farmer-1',
          rateeId: 'buyer-1',
          rateeRole: 'buyer',
          stars: 4,
        );

    test('not rated before, rated right after the rating is sent', () async {
      refuseReads();
      answerSync({'status': 'success', 'serverVersion': 1});
      expect(await rated(), isFalse);

      await rateBuyer();

      expect(await rated(), isTrue);
    });

    test('still rated after a reload of the page', () async {
      refuseReads();
      answerSync({'status': 'success', 'serverVersion': 1});
      await rateBuyer();

      // A new repository: the session is gone, the browser's storage stays.
      final reloaded = WebRatingRepository(api: api);
      expect(
        await reloaded.hasRated(orderId: 'order-1', rateeId: 'buyer-1'),
        isTrue,
      );
      // Another order is not touched.
      expect(
        await reloaded.hasRated(orderId: 'order-2', rateeId: 'buyer-1'),
        isFalse,
      );
    });

    test('an "already rated" answer is remembered too', () async {
      refuseReads();
      answerSync({
        'status': 'conflict',
        'serverVersion': 1,
        'message': 'Rating already exists.',
      });

      await expectLater(rateBuyer(), throwsA(isA<AlreadyRatedException>()));

      expect(await rated(), isTrue);
    });

    test('a refused rating is not remembered', () async {
      refuseReads();
      answerSync({
        'status': 'error',
        'message': 'RATING_VALIDATION: stars must be 1 to 5.',
      });

      await expectLater(rateBuyer(), throwsA(isA<SyncRejectedException>()));

      expect(await rated(), isFalse);
    });

    test('the server still answers for a rating given elsewhere', () async {
      when(() => api.get<Map<String, dynamic>>('/ratings/order-1:buyer-1'))
          .thenAnswer(
        (_) async => {
          'rating': {'ratingId': 'order-1:buyer-1'},
        },
      );

      expect(await rated(), isTrue);
    });
  });
}
