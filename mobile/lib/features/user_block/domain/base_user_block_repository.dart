import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_config.dart';

/// WC-281 (`specs/contracts/lite-mode.md` section 5): the users the
/// signed-in user has blocked.
///
/// Platform implementations send the change: the phone queues a
/// `user_block` operation for the next sync (so a block made offline goes
/// out later), web posts it to `/sync` at once. Both keep the user's own
/// list on the device, so the conversation menu reads "Unblock" without a
/// call, and both refresh it from `GET /user/profile` when they can.
abstract class BaseUserBlockRepository {
  BaseUserBlockRepository({
    ApiClient? api,
    Future<SharedPreferences> Function()? preferences,
  })  : _api = api,
        _preferences = preferences ?? SharedPreferences.getInstance;

  final ApiClient? _api;
  final Future<SharedPreferences> Function() _preferences;

  static const String keyPrefix = 'lite_blocks_v1:';

  static String _key(String userId) => '$keyPrefix$userId';

  /// Sends the block ([blocked] true) or the unblock. Throws when it could
  /// not be queued or the server refused it; nothing is remembered then.
  @protected
  Future<void> send({
    required String userId,
    required String otherUserId,
    required bool blocked,
  });

  /// Blocks or unblocks [otherUserId], then remembers it on the device.
  Future<void> setBlocked({
    required String userId,
    required String otherUserId,
    required bool blocked,
  }) async {
    await send(userId: userId, otherUserId: otherUserId, blocked: blocked);
    final ids = await _read(userId);
    if (blocked) {
      ids.add(otherUserId);
    } else {
      ids.remove(otherUserId);
    }
    await _write(userId, ids);
  }

  /// The server refused a queued block ([blocked] true) or unblock for
  /// good: the device's list goes back to what it was before that change.
  Future<void> revertRefused({
    required String userId,
    required String otherUserId,
    required bool blocked,
  }) async {
    final ids = await _read(userId);
    if (blocked) {
      ids.remove(otherUserId);
    } else {
      ids.add(otherUserId);
    }
    await _write(userId, ids);
  }

  /// Whether [userId] has blocked [otherUserId], as this device knows it.
  Future<bool> isBlocked({
    required String userId,
    required String otherUserId,
  }) async =>
      (await _read(userId)).contains(otherUserId);

  /// Reads the user's list from the server into the device. Best effort and
  /// silent: offline, or a profile without the list (the full app's server),
  /// leaves what the device holds.
  Future<void> refresh(String userId) async {
    final api = _api;
    if (api == null) return;
    try {
      final response = await api.get<Map<String, dynamic>>(
        ApiConfig.userProfileEndpoint,
      );
      final profile = response['user'] is Map<String, dynamic>
          ? response['user'] as Map<String, dynamic>
          : response;
      final ids = profile['blockedUserIds'];
      if (ids is! List) return;
      await _write(userId, ids.whereType<String>().toSet());
    } on Object catch (e) {
      debugPrint('[UserBlock] refresh failed: $e');
    }
  }

  /// Drops the list kept for [userId] (sign-out, account deletion).
  Future<void> forgetUser(String userId) async {
    try {
      await (await _preferences()).remove(_key(userId));
    } on Object catch (e) {
      debugPrint('[UserBlock] forget failed: $e');
    }
  }

  /// Drops the list this device kept for [userId], on the app's own
  /// preferences: what the sign-out forgetter calls.
  static Future<void> forgetStoredUser(String userId) async {
    try {
      await (await SharedPreferences.getInstance()).remove(_key(userId));
    } on Object catch (e) {
      debugPrint('[UserBlock] forget failed: ${e.runtimeType}');
    }
  }

  Future<Set<String>> _read(String userId) async {
    try {
      final prefs = await _preferences();
      return (prefs.getStringList(_key(userId)) ?? const []).toSet();
    } on Object {
      return <String>{};
    }
  }

  Future<void> _write(String userId, Set<String> ids) async {
    try {
      final prefs = await _preferences();
      await prefs.setStringList(_key(userId), ids.toList()..sort());
    } on Object catch (e) {
      debugPrint('[UserBlock] write failed: $e');
    }
  }
}
