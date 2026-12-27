import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A listing owner's number as the server revealed it to this buyer
/// (`POST /contact/reveal`, `specs/contracts/lite-mode.md` section 3).
class RevealedContact {
  final String ownerId;
  final String displayName;
  final String phone;

  const RevealedContact({
    required this.ownerId,
    required this.displayName,
    required this.phone,
  });
}

/// Where [RevealedContactStore] keeps its values: string keys and values.
abstract class RevealedContactStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Iterable<String>> keys();
}

/// The phone: the platform's secure store (Keystore-backed), the one the
/// drop-off handoff uses. A number is someone's personal data and must not
/// sit readable in the app's preferences file.
class SecureRevealedContactStorage implements RevealedContactStorage {
  const SecureRevealedContactStorage([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Iterable<String>> keys() async => (await _storage.readAll()).keys;
}

/// Web: the browser's storage through the app's preferences. Tests too.
class PreferencesRevealedContactStorage implements RevealedContactStorage {
  const PreferencesRevealedContactStorage([
    this._preferences = SharedPreferences.getInstance,
  ]);

  final Future<SharedPreferences> Function() _preferences;

  @override
  Future<String?> read(String key) async =>
      (await _preferences()).getString(key);

  @override
  Future<void> write(String key, String value) async {
    await (await _preferences()).setString(key, value);
  }

  @override
  Future<void> delete(String key) async {
    await (await _preferences()).remove(key);
  }

  @override
  Future<Iterable<String>> keys() async =>
      (await _preferences()).getKeys().toList();
}

/// WC-281: the numbers a Lite buyer already revealed, kept on the device per
/// user and listing so Call works offline afterwards and a second tap never
/// counts against the daily limit. Also remembers that the user has read the
/// disclaimer before a first reveal.
///
/// On the phone they sit in the secure store, on web in the browser's
/// storage ([RevealedContactStorage]); not in the listing rows, so there is
/// no schema change and one code path for both platforms. They leave with
/// the session, however it ends (sign-out, a lapsed or refused session,
/// account deletion: [forgetUser]), and another user's are dropped when
/// someone else signs in ([forgetOthers]). Never throws, and never logs
/// what it holds: a failed read is "not revealed yet", a failed write costs
/// one more reveal.
class RevealedContactStore {
  RevealedContactStore({RevealedContactStorage? storage})
      : _storage = storage ?? defaultStorage();

  /// The secure store on the phone, the preferences on web.
  static RevealedContactStorage defaultStorage() =>
      debugStorageOverride ??
      (kIsWeb
          ? const PreferencesRevealedContactStorage()
          : const SecureRevealedContactStorage());

  /// Tests replace the platform store (the secure store has no test
  /// channel).
  @visibleForTesting
  static RevealedContactStorage? debugStorageOverride;

  final RevealedContactStorage _storage;

  static const String keyPrefix = 'lite_contact_v1:';

  static String _userPrefix(String userId) => '$keyPrefix$userId:';

  static String _key(String userId, String listingType, String listingId) =>
      '${_userPrefix(userId)}$listingType:$listingId';

  static String _disclaimerKey(String userId) =>
      '${_userPrefix(userId)}disclaimer';

  Future<RevealedContact?> read(
    String userId,
    String listingType,
    String listingId,
  ) async {
    try {
      final raw = await _storage.read(_key(userId, listingType, listingId));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final phone = decoded['phone'];
      if (phone is! String || phone.trim().isEmpty) return null;
      return RevealedContact(
        ownerId: decoded['ownerId'] as String? ?? '',
        displayName: decoded['displayName'] as String? ?? '',
        phone: phone,
      );
    } on Object catch (e) {
      debugPrint('[RevealedContactStore] read failed: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> write(
    String userId,
    String listingType,
    String listingId,
    RevealedContact contact,
  ) async {
    try {
      await _storage.write(
        _key(userId, listingType, listingId),
        jsonEncode({
          'ownerId': contact.ownerId,
          'displayName': contact.displayName,
          'phone': contact.phone,
        }),
      );
    } on Object catch (e) {
      debugPrint('[RevealedContactStore] write failed: ${e.runtimeType}');
    }
  }

  /// Whether [userId] has confirmed the disclaimer before a reveal.
  Future<bool> disclaimerSeen(String userId) async {
    try {
      return await _storage.read(_disclaimerKey(userId)) == 'true';
    } on Object {
      return false;
    }
  }

  Future<void> markDisclaimerSeen(String userId) async {
    try {
      await _storage.write(_disclaimerKey(userId), 'true');
    } on Object catch (e) {
      debugPrint(
        '[RevealedContactStore] disclaimer write failed: ${e.runtimeType}',
      );
    }
  }

  /// Drops everything kept for [userId].
  Future<void> forgetUser(String userId) =>
      _forgetWhere((key) => key.startsWith(_userPrefix(userId)));

  /// Drops what any user other than [userId] left on this device.
  Future<void> forgetOthers(String userId) =>
      _forgetWhere((key) => !key.startsWith(_userPrefix(userId)));

  /// Drops every revealed number and disclaimer mark on this device,
  /// whoever left them: for a start with nobody signed in.
  Future<void> forgetAll() => _forgetWhere((_) => true);

  Future<void> _forgetWhere(bool Function(String key) matches) async {
    try {
      for (final key in (await _storage.keys()).toList()) {
        if (key.startsWith(keyPrefix) && matches(key)) {
          await _storage.delete(key);
        }
      }
    } on Object catch (e) {
      debugPrint('[RevealedContactStore] forget failed: ${e.runtimeType}');
    }
  }

  /// [forgetUser] on the app's own store: what the sign-out forgetter calls.
  static Future<void> forgetStoredUser(String userId) =>
      RevealedContactStore().forgetUser(userId);
}
