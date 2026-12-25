import 'dart:convert';

import 'package:flutter/foundation.dart';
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

/// WC-281: the numbers a Lite buyer already revealed, kept on the device per
/// user and listing so Call works offline afterwards and a second tap never
/// counts against the daily limit. Also remembers that the user has read the
/// disclaimer before a first reveal.
///
/// Kept in the app's preferences (the browser's storage on web), not in the
/// listing rows: no schema changes, and the same code runs on both
/// platforms. Dropped when the user signs out on purpose or deletes the
/// account ([forgetUser]). Never throws: a failed read is "not revealed
/// yet", a failed write costs one more reveal.
class RevealedContactStore {
  RevealedContactStore({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferences;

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
      final prefs = await _preferences();
      final raw = prefs.getString(_key(userId, listingType, listingId));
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
      debugPrint('[RevealedContactStore] read failed: $e');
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
      final prefs = await _preferences();
      await prefs.setString(
        _key(userId, listingType, listingId),
        jsonEncode({
          'ownerId': contact.ownerId,
          'displayName': contact.displayName,
          'phone': contact.phone,
        }),
      );
    } on Object catch (e) {
      debugPrint('[RevealedContactStore] write failed: $e');
    }
  }

  /// Whether [userId] has confirmed the disclaimer before a reveal.
  Future<bool> disclaimerSeen(String userId) async {
    try {
      final prefs = await _preferences();
      return prefs.getBool(_disclaimerKey(userId)) ?? false;
    } on Object {
      return false;
    }
  }

  Future<void> markDisclaimerSeen(String userId) async {
    try {
      final prefs = await _preferences();
      await prefs.setBool(_disclaimerKey(userId), true);
    } on Object catch (e) {
      debugPrint('[RevealedContactStore] disclaimer write failed: $e');
    }
  }

  /// Drops everything kept for [userId].
  Future<void> forgetUser(String userId) async {
    try {
      final prefs = await _preferences();
      final prefix = _userPrefix(userId);
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(prefix)) await prefs.remove(key);
      }
    } on Object catch (e) {
      debugPrint('[RevealedContactStore] forget failed: $e');
    }
  }

  /// [forgetUser] on the app's own store: what the sign-out forgetter calls.
  static Future<void> forgetStoredUser(String userId) =>
      RevealedContactStore().forgetUser(userId);
}
