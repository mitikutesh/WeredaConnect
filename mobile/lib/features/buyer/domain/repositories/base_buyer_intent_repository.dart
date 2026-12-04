import 'package:wereda_connect/core/models/buyer_intent.dart';

/// Abstract base for buyer intent repositories.
///
/// Extracted from BuyerIntentRepository so both mobile (Isar) and
/// web (HTTP-only) implementations can share the same BLoC interface.
abstract class BaseBuyerIntentRepository {
  Future<BuyerIntent> createIntent({
    required String buyerId,
    required String cropType,
    required double quantityNeeded,
    required double maxPricePerKg,
    required String deliveryWoreda,
    String? placeId,
    DateTime? neededByDate,
  });

  Future<List<BuyerIntent>> getActiveIntents(String buyerId);

  /// SIM-56: brings back the buyer's own requests the server holds
  /// (`GET /intents`) that this device does not, so My Requests is not empty
  /// after a web reload or on a new phone. Never overwrites what the device
  /// has (its own changes win). FUP-305: when the server's answer is
  /// complete (`IntentWire.isComplete`), an active request it no longer
  /// lists leaves the device, but only one the server was known to hold
  /// before the read (a read-back listed it, [BuyerIntent.serverListed], or
  /// on mobile the server accepted its `create`) and with no change still to
  /// send. Returns
  /// the ids of the requests it added, empty when none. Throws when the read
  /// fails (offline, an old server), changing nothing; callers treat it as
  /// best effort and go on with what the device has. Empty, with no
  /// request, without an API client (tests).
  Future<List<String>> refreshFromServer(String buyerId);

  Future<BuyerIntent?> getIntentById(String intentId);

  Future<void> updateMatchCount(
    String intentId,
    int count,
    DateTime lastMatchedAt,
  );

  Future<void> updateLastViewed(String intentId);

  Future<void> fulfillIntent(String intentId);

  Future<void> deleteIntent(String intentId);
}
