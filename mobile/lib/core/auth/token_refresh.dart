import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/auth/offline_auth_cache.dart'
    if (dart.library.html) 'package:wereda_connect/core/auth/offline_auth_cache_web.dart';
import 'package:wereda_connect/core/auth/session_signals.dart';
import 'package:wereda_connect/core/network/api_config.dart';
import 'package:wereda_connect/core/network/json_body.dart';

/// Persists refreshed tokens to the offline cache (tokens + 48h timestamp).
typedef RefreshedTokensWriter = Future<void> Function(
  String phoneNumber,
  AuthTokens tokens,
);

/// Builds the client that carries the refresh token to `POST /auth/refresh`,
/// shared by `main.dart` and `main_web.dart`.
///
/// It copies [apiDio]'s base configuration and shares its
/// `httpClientAdapter`, the same way the interceptor's retry client does. On
/// mobile that adapter is the one `applyCertPinning` installed on the API
/// client, so the refresh call trusts only the bundled Amazon Trust Services
/// roots (MOB-02: a separate plain Dio used the system trust store, and a
/// rogue CA on the path could read the refresh token). On web it is the
/// browser adapter; the browser owns TLS there.
///
/// The client has none of [apiDio]'s interceptors (the auth interceptor
/// would deadlock on its own refresh); [interceptors] are safe extras such
/// as data-usage metering.
Dio buildRefreshDio(Dio apiDio, {List<Interceptor> interceptors = const []}) {
  final refreshDio = Dio(
    BaseOptions(
      baseUrl: apiDio.options.baseUrl,
      connectTimeout: apiDio.options.connectTimeout,
      receiveTimeout: apiDio.options.receiveTimeout,
      headers: Map<String, dynamic>.from(apiDio.options.headers),
    ),
  );
  refreshDio.httpClientAdapter = apiDio.httpClientAdapter;
  refreshDio.interceptors.addAll(interceptors);
  return refreshDio;
}

/// Builds the [AuthInterceptor] refresh callback shared by `main.dart` and
/// `main_web.dart` (they used to carry two hand-rolled copies).
///
/// On success it writes the active token slots the interceptor reads and
/// refreshes the offline cache through [OfflineAuthCache.updateTokens], which
/// also restarts the 48h offline session clock. The old copies wrote the
/// cached tokens by hand and skipped that timestamp, so an actively used
/// session still expired 48h after the original login. Then it raises
/// [SessionSignals.tokensRefreshed] so the AuthBloc takes the new ID token's
/// role (FUP-608).
///
/// When the server rejects the refresh token (400/401) it returns null (the
/// interceptor then clears the tokens) and raises
/// [SessionSignals.sessionExpired] so the AuthBloc logs the user out.
/// Transient failures are rethrown and keep the refresh token.
///
/// FUP-82: the answer can come after the session it refreshed is gone (a
/// logout went ahead while the refresh was in flight, or another user has
/// signed in since, here or in another web tab). Then nothing is written and
/// no expiry is raised: the new tokens would put the old session back after
/// the local clear, or overwrite the next user's. The refreshed ID token is
/// still returned, so the interceptor can finish the old session's own
/// request with it.
Future<String?> Function(String refreshToken) buildRefreshTokenCallback({
  required Dio refreshDio,
  required FlutterSecureStorage storage,
  RefreshedTokensWriter? writeCachedTokens,
  SessionSignals? signals,
}) {
  final writer = writeCachedTokens ??
      (String phone, AuthTokens tokens) =>
          OfflineAuthCache().updateTokens(phone, tokens);
  final sessionSignals = signals ?? SessionSignals.instance;

  return (String refreshToken) async {
    // The session this refresh belongs to: this app's session count, and the
    // refresh token in the shared slot (another web tab changes only that).
    final generation = sessionSignals.generation;
    bool sameGeneration() => sessionSignals.generation == generation;
    // Whether this refresh's session is still the stored one. With
    // [orCleared], an empty slot counts too: another web tab of the same
    // account may have cleared it after its own refused refresh.
    Future<bool> stillStored({bool orCleared = false}) async {
      if (!sameGeneration()) return false;
      try {
        final stored = await storage.read(key: 'refresh_token');
        final cleared = stored == null || stored.isEmpty;
        if (stored != refreshToken && !(orCleared && cleared)) return false;
      } on Object {
        // An unreadable slot proves nothing; the session count decides.
      }
      return sameGeneration();
    }

    try {
      final response = await refreshDio.post<dynamic>(
        ApiConfig.refreshEndpoint,
        data: {'refreshToken': refreshToken},
      );
      // On web, response.data may be a String. Decode if needed.
      final data = requireJsonMap(response.data, what: 'refresh response');
      final tokenData = data['tokens'] as Map<String, dynamic>;
      final expiresIn = (tokenData['expiresIn'] as num?)?.toInt() ?? 3600;
      final tokens = AuthTokens(
        accessToken: tokenData['accessToken'] as String,
        idToken: tokenData['idToken'] as String,
        refreshToken: tokenData['refreshToken'] as String? ?? refreshToken,
        expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      );

      if (!await stillStored()) {
        debugPrint('[TokenRefresh] session ended while refreshing; not kept');
        return tokens.idToken;
      }

      // Active slots read by the AuthInterceptor. The ID token is the bearer
      // (carries custom:role); the access token is kept for server-side
      // revocation on logout. The session count is checked before each
      // write: a logout that starts between them moves it on first.
      final slots = {
        'access_token': tokens.accessToken,
        'id_token': tokens.idToken,
        'refresh_token': tokens.refreshToken,
      };
      for (final MapEntry(:key, :value) in slots.entries) {
        if (!sameGeneration()) return tokens.idToken;
        await storage.write(key: key, value: value);
      }

      // Offline cache + 48h session timestamp, so AuthBloc sees fresh tokens.
      final phone = await storage.read(key: 'current_user_phone');
      if (phone != null && phone.isNotEmpty && sameGeneration()) {
        try {
          await writer(phone, tokens);
        } on Object catch (e) {
          debugPrint('[TokenRefresh] offline cache update failed: $e');
        }
      }

      // FUP-608: the AuthBloc takes the role of the new ID token (after an
      // admin role change the app shows the new role's screens).
      if (sameGeneration()) sessionSignals.tokensRefreshed(tokens);

      // The ID token becomes the new bearer for retried requests.
      return tokens.idToken;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      if (statusCode == 400 || statusCode == 401) {
        // The session is over unless it ended here first or another
        // session took the slot: a refused refresh of an ended session must
        // not sign out whoever came next. An emptied slot still signs out:
        // another tab of this account found the same token dead.
        if (await stillStored(orCleared: true)) {
          sessionSignals.sessionExpired();
        }
        return null;
      }
      rethrow;
    }
  };
}
