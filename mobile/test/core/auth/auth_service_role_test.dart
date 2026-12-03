import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/auth_service.dart';
import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/auth/offline_auth_cache.dart';
import 'package:wereda_connect/core/models/user.dart';

class _MockOfflineAuthCache extends Mock implements OfflineAuthCache {}

/// An ID token whose payload carries `custom:role` [role] when given.
String _idToken({String? role}) {
  String part(Map<String, Object?> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.'
      '${part({'sub': 'user-001', if (role != null) 'custom:role': role})}.s';
}

/// F-34: the authoritative role comes from the server login response.
/// `AuthService.loginOnline` must resolve it case-insensitively and FAIL CLOSED
/// (never silently default to farmer) when the role is unrecognized or missing.
///
/// The online login path itself is gated behind `Environment.isApiConfigured`
/// (compile-time `--dart-define`, empty under plain `flutter test`), so the
/// fail-closed parse logic is unit-tested directly via the extracted
/// `resolveServerRole`.
void main() {
  group('resolveServerRole', () {
    test('resolves each of the three known roles', () {
      expect(resolveServerRole('farmer'), UserRole.farmer);
      expect(resolveServerRole('trucker'), UserRole.trucker);
      expect(resolveServerRole('buyer'), UserRole.buyer);
    });

    test('matches case-insensitively', () {
      expect(resolveServerRole('BUYER'), UserRole.buyer);
      expect(resolveServerRole('Trucker'), UserRole.trucker);
      expect(resolveServerRole('FaRmEr'), UserRole.farmer);
    });

    test('returns null for an unrecognized role (fail-closed, never farmer)',
        () {
      expect(resolveServerRole('wizard'), isNull);
      // "admin" is not a mobile app role — it must not resolve to anything.
      expect(resolveServerRole('admin'), isNull);
    });

    test('returns null for a missing, empty, or blank role', () {
      expect(resolveServerRole(null), isNull);
      expect(resolveServerRole(''), isNull);
      expect(resolveServerRole('   '), isNull);
    });
  });

  // FUP-608: after an admin role change the cached ID token (refreshed since)
  // can be newer than the cached profile; offline login takes its role.
  group('loginOffline role', () {
    const phone = '+251911234567';
    late _MockOfflineAuthCache cache;

    setUp(() {
      cache = _MockOfflineAuthCache();
      when(() => cache.hasCachedCredentials(phone))
          .thenAnswer((_) async => true);
      when(() => cache.verifyPassword(phone, 'pw'))
          .thenAnswer((_) async => true);
      when(() => cache.getCachedUser(phone)).thenAnswer(
        (_) async => User()
          ..userId = 'user-001'
          ..phoneNumber = phone
          ..name = 'Abebe'
          ..role = UserRole.farmer
          ..woreda = 'Jimma'
          ..createdAt = DateTime.utc(2026)
          ..updatedAt = DateTime.utc(2026)
          ..version = 1,
      );
    });

    Future<UserRole?> offlineRole(String idToken) async {
      when(() => cache.getCachedTokens(phone)).thenAnswer(
        (_) async => AuthTokens(
          accessToken: 'a',
          refreshToken: 'r',
          idToken: idToken,
        ),
      );
      final service = AuthService(dio: Dio(), offlineCache: cache);
      final result =
          await service.loginOffline(phoneNumber: phone, password: 'pw');
      expect(result.isSuccess, isTrue);
      return result.role;
    }

    test('the cached ID token role wins over the cached profile', () async {
      expect(await offlineRole(_idToken(role: 'buyer')), UserRole.buyer);
      expect(await offlineRole(_idToken(role: 'trucker')), UserRole.trucker);
    });

    test('an unreadable token, or one with no role, keeps the profile role',
        () async {
      expect(await offlineRole('opaque'), UserRole.farmer);
      expect(await offlineRole(_idToken()), UserRole.farmer);
    });
  });
}
