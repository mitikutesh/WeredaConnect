import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/rating.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';

/// Web-only rating repository. All operations use HTTP via [ApiClient];
/// no Isar dependency.
class WebRatingRepository extends BaseRatingRepository {
  static const _uuid = Uuid();
  final ApiClient _api;

  WebRatingRepository({required ApiClient api}) : _api = api;

  static String ratingIdFor(String orderId, String rateeId) =>
      '$orderId:$rateeId';

  /// WC-281: localStorage key prefix of the ratings this browser knows were
  /// given: sent from here, or answered "already rated" by the server. A
  /// rating id is one per order and ratee, and only one user may rate that
  /// pair, so the key needs no user id.
  static const _ratedKeyPrefix = 'rating_given_';

  /// The same ids for this session, should the browser's storage fail.
  final Set<String> _given = {};

  /// Remember that [ratingId] exists on the server. [hasRated] then answers
  /// from here: the read of a rating the user gave can be refused (a Lite
  /// farmer reading the rating of a buyer got 403), and the button must not
  /// offer a second rating.
  Future<void> _rememberGiven(String ratingId) async {
    _given.add(ratingId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_ratedKeyPrefix$ratingId', true);
    } on Object {
      // The session set still holds it.
    }
  }

  Future<bool> _knownGiven(String ratingId) async {
    if (_given.contains(ratingId)) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('$_ratedKeyPrefix$ratingId') ?? false;
    } on Object {
      return false;
    }
  }

  /// The server's refusal of an idempotency key it already holds for another
  /// payload (sync-protocol.md 1.38.0).
  static const _idempotencyKeyReusedPrefix =
      'SYNC_VALIDATION: idempotency key already used for a different '
      'operation payload';

  @override
  Future<Rating> createRating({
    required String orderId,
    required String raterId,
    required String rateeId,
    required String rateeRole,
    required int stars,
    String? comment,
  }) async {
    final ratingId = ratingIdFor(orderId, rateeId);
    final now = DateTime.now().toUtc().toIso8601String();
    final trimmedComment = comment?.trim();

    final response = await _api.post<Map<String, dynamic>>(
      '/sync',
      data: {
        'syncBatchId': _uuid.v4(),
        'clientId': 'web',
        'operations': [
          {
            'operationId': _uuid.v4(),
            'entityType': 'rating',
            'action': 'create',
            'entityId': ratingId,
            'timestamp': now,
            'idempotencyKey': 'web_rating_$ratingId',
            'data': {
              'ratingId': ratingId,
              'orderId': orderId,
              'raterId': raterId,
              'rateeId': rateeId,
              'rateeRole': rateeRole,
              'stars': stars,
              if (trimmedComment != null && trimmedComment.isNotEmpty)
                'comment': trimmedComment,
              'version': 1,
            },
          },
        ],
      },
    );
    try {
      ensureSyncSucceeded(response);
    } on SyncConflictException {
      // One rating per order and ratee: the server already has this one
      // (e.g. sent from the phone), so this create changed nothing.
      await _rememberGiven(ratingId);
      throw const AlreadyRatedException();
    } on SyncRejectedException catch (e) {
      // The key is fixed per order and ratee, so a second rating with other
      // stars or comment reuses it and the server refuses the new payload
      // (sync-protocol.md 1.38.0, SIM-28): this ratee is already rated.
      if (e.message.startsWith(_idempotencyKeyReusedPrefix)) {
        await _rememberGiven(ratingId);
        throw const AlreadyRatedException();
      }
      rethrow;
    }
    await _rememberGiven(ratingId);

    return Rating()
      ..ratingId = ratingId
      ..orderId = orderId
      ..raterId = raterId
      ..rateeId = rateeId
      ..rateeRole = rateeRole
      ..stars = stars
      ..comment = (trimmedComment != null && trimmedComment.isNotEmpty)
          ? trimmedComment
          : null
      ..createdAt = DateTime.now().toUtc()
      ..updatedAt = DateTime.now().toUtc()
      ..version = 1;
  }

  @override
  Future<bool> hasRated({
    required String orderId,
    required String rateeId,
  }) async {
    final ratingId = ratingIdFor(orderId, rateeId);
    // WC-281: a rating given from this browser is rated, whatever the read
    // below answers.
    if (await _knownGiven(ratingId)) return true;
    try {
      final data = await _api.get<Map<String, dynamic>>('/ratings/$ratingId');
      return data['rating'] != null;
    } on Object {
      // 404 / offline → treat as not rated (create is idempotent server-side).
      return false;
    }
  }

  @override
  Future<List<Rating>> getRatingsForRatee(String rateeId) async {
    try {
      final data = await _api.get<Map<String, dynamic>>(
        '/ratings',
        queryParameters: {'rateeId': rateeId},
      );
      final list = (data['ratings'] as List?) ?? const [];
      return list.map((e) => _parseRating(e as Map<String, dynamic>)).toList();
    } on Object {
      return const [];
    }
  }

  @override
  Future<RatingSummary> getRatingSummary(String rateeId) async {
    try {
      // Only the aggregate is used: smallest page (see RatingRepository).
      final data = await _api.get<Map<String, dynamic>>(
        '/ratings',
        queryParameters: {'rateeId': rateeId, 'limit': '1'},
      );
      final summary = data['summary'] as Map<String, dynamic>?;
      if (summary == null) return RatingSummary.empty;
      return RatingSummary(
        average: (summary['average'] as num?)?.toDouble() ?? 0,
        count: (summary['count'] as num?)?.toInt() ?? 0,
      );
    } on Object {
      return RatingSummary.empty;
    }
  }

  Rating _parseRating(Map<String, dynamic> m) {
    return Rating()
      ..ratingId = m['ratingId'] as String? ?? ''
      ..orderId = m['orderId'] as String? ?? ''
      ..raterId = m['raterId'] as String? ?? ''
      ..rateeId = m['rateeId'] as String? ?? ''
      ..rateeRole = m['rateeRole'] as String? ?? ''
      ..stars = (m['stars'] as num?)?.toInt() ?? 0
      ..comment = m['comment'] as String?
      ..createdAt =
          DateTime.tryParse(m['createdAt'] as String? ?? '') ?? DateTime.now()
      ..updatedAt =
          DateTime.tryParse(m['updatedAt'] as String? ?? '') ?? DateTime.now()
      ..version = (m['version'] as num?)?.toInt() ?? 1;
  }
}
