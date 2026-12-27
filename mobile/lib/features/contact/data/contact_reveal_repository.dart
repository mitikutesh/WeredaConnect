import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_config.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';

/// Why a reveal did not give a number (`specs/contracts/lite-mode.md`
/// section 3).
enum ContactRevealFailure {
  /// No network, and this listing's number was never revealed on this
  /// device.
  offline,

  /// `CONTACT_RATE_LIMITED` (429): 30 listings a day.
  rateLimited,

  /// `CONTACT_BLOCKED` (403): one of the two blocked the other.
  blocked,

  /// `CONTACT_NOT_FOUND` (404): the listing is gone or no longer active.
  notFound,

  /// `CONTACT_FORBIDDEN` (403): the caller is not a buyer.
  forbidden,

  /// `FRAUD_ACCOUNT_HELD` (403): the buyer's account is under review; only
  /// support can lift it.
  accountHeld,

  /// Any other 429: the shared per-minute limiter, not the daily limit.
  /// A minute later the same call passes.
  busy,

  /// `CONTACT_UNAVAILABLE` (503): the server cannot answer now; later it
  /// can.
  unavailable,

  /// Anything else: `CONTACT_VALIDATION`, a server error, a response with
  /// no number.
  failed,
}

class ContactRevealException implements Exception {
  const ContactRevealException(this.failure);

  final ContactRevealFailure failure;

  @override
  String toString() => 'ContactRevealException: ${failure.name}';
}

/// WC-281: a Lite buyer asks for the phone number behind a crop listing or a
/// trip. The first reveal of a listing needs the network; the answer is kept
/// on the device ([RevealedContactStore]), so later calls work offline and
/// send nothing.
class ContactRevealRepository {
  ContactRevealRepository({
    required ApiClient api,
    RevealedContactStore? store,
  })  : _api = api,
        _store = store ?? RevealedContactStore();

  final ApiClient _api;
  final RevealedContactStore _store;

  static const String cropListing = 'crop';
  static const String tripListing = 'trip';

  /// The number already revealed to [userId] for this listing, or null.
  Future<RevealedContact?> cached({
    required String userId,
    required String listingType,
    required String listingId,
  }) =>
      _store.read(userId, listingType, listingId);

  Future<bool> disclaimerSeen(String userId) => _store.disclaimerSeen(userId);

  Future<void> markDisclaimerSeen(String userId) =>
      _store.markDisclaimerSeen(userId);

  /// Reveals the owner's number, from the device when it is there, else from
  /// the server. Throws [ContactRevealException].
  Future<RevealedContact> reveal({
    required String userId,
    required String listingType,
    required String listingId,
  }) async {
    final kept = await _store.read(userId, listingType, listingId);
    if (kept != null) return kept;

    final Map<String, dynamic> response;
    try {
      response = await _api.post<Map<String, dynamic>>(
        ApiConfig.contactRevealEndpoint,
        data: {'listingType': listingType, 'listingId': listingId},
      );
    } on NetworkException {
      throw const ContactRevealException(ContactRevealFailure.offline);
    } on ApiException catch (e) {
      throw ContactRevealException(_failureOf(e));
    }

    final phone = response['phone'];
    if (phone is! String || phone.trim().isEmpty) {
      throw const ContactRevealException(ContactRevealFailure.failed);
    }
    final contact = RevealedContact(
      ownerId: response['ownerId'] as String? ?? '',
      displayName: response['displayName'] as String? ?? '',
      phone: phone.trim(),
    );
    await _store.write(userId, listingType, listingId, contact);
    return contact;
  }

  static ContactRevealFailure _failureOf(ApiException e) => switch (e.code) {
        'CONTACT_RATE_LIMITED' => ContactRevealFailure.rateLimited,
        'CONTACT_BLOCKED' => ContactRevealFailure.blocked,
        'CONTACT_NOT_FOUND' => ContactRevealFailure.notFound,
        'CONTACT_FORBIDDEN' => ContactRevealFailure.forbidden,
        fraudAccountHeldCode => ContactRevealFailure.accountHeld,
        'CONTACT_UNAVAILABLE' => ContactRevealFailure.unavailable,
        'CONTACT_VALIDATION' => ContactRevealFailure.failed,
        // The status alone, should the body carry no code.
        _ => switch (e.statusCode) {
            429 => ContactRevealFailure.busy,
            404 => ContactRevealFailure.notFound,
            503 => ContactRevealFailure.unavailable,
            _ => ContactRevealFailure.failed,
          },
      };
}
