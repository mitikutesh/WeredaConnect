import 'package:wereda_connect/core/models/buyer_intent.dart';

/// SIM-56: the buyer's own requests as `GET /intents` returns them
/// (push-alerts-api.md 1.6.0). Shared by the Isar and the web repository so
/// both read the server's rows alike.
abstract final class IntentWire {
  /// The read: the caller's active requests, keyed by the token, never a
  /// parameter.
  static const String path = '/intents';

  /// The requests in a `GET /intents` body, each owned by [buyerId] (the
  /// server returns only the caller's rows and does not repeat the id). A
  /// row without an id or a crop is skipped; a body of another shape is no
  /// rows. The server-only rows come back active and [BuyerIntent.serverListed]
  /// with no match count yet: the matcher fills it in.
  static List<BuyerIntent> parseList(Object? body, {required String buyerId}) {
    if (body is! Map) return const [];
    final rows = body['intents'];
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (row is Map) _parse(row, buyerId),
    ].whereType<BuyerIntent>().toList();
  }

  /// FUP-305: whether the body is the whole of the caller's active
  /// requests, so a request it lacks is gone from the server. Only when the
  /// server says so (`complete: true`, push-alerts-api.md 1.6.0: it read
  /// every page of the buyer's partition and left no row out as unreadable)
  /// and every row is one [parseList] reads. An older server, a body of
  /// another shape or a row this app cannot read is not complete.
  static bool isComplete(Object? body) {
    if (body is! Map || body['complete'] != true) return false;
    final rows = body['intents'];
    return rows is List && rows.every((row) => row is Map && _readable(row));
  }

  static bool _readable(Map<dynamic, dynamic> row) {
    final intentId = row['intentId'];
    final cropType = row['cropType'];
    return intentId is String &&
        intentId.isNotEmpty &&
        cropType is String &&
        cropType.isNotEmpty;
  }

  static BuyerIntent? _parse(Map<dynamic, dynamic> row, String buyerId) {
    if (!_readable(row)) return null;
    final intentId = row['intentId'] as String;
    final cropType = row['cropType'] as String;
    final createdAt = _date(row['createdAt']) ?? DateTime.now().toUtc();
    return BuyerIntent()
      ..intentId = intentId
      ..buyerId = buyerId
      ..cropType = cropType
      ..quantityNeeded = _number(row['quantityNeeded'])
      ..maxPricePerKg = _number(row['maxPricePerKg'])
      ..deliveryWoreda = row['deliveryWoreda'] as String? ?? ''
      ..neededByDate = _date(row['neededByDate'])
      ..status = BuyerIntentStatus.active
      ..createdAt = createdAt
      ..updatedAt = _date(row['updatedAt']) ?? createdAt
      ..matchCount = 0
      ..serverListed = true
      ..version = (row['version'] as num?)?.toInt() ?? 1;
  }

  static double _number(Object? value) => switch (value) {
        final num n => n.toDouble(),
        final String s => double.tryParse(s) ?? 0,
        _ => 0,
      };

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;
}
