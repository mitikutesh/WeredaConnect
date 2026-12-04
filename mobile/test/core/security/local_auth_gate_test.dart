import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/security/local_auth_gate.dart';

class MockLocalAuthentication extends Mock implements LocalAuthentication {}

void main() {
  late MockLocalAuthentication auth;
  late DeviceLocalAuthGate gate;

  setUp(() {
    auth = MockLocalAuthentication();
    gate = DeviceLocalAuthGate(auth: auth);
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => true);
    when(() => auth.canCheckBiometrics).thenAnswer((_) async => true);
  });

  void stubAuthenticate(Future<bool> Function() answer) {
    when(
      () => auth.authenticate(
        localizedReason: any(named: 'localizedReason'),
        biometricOnly: any(named: 'biometricOnly'),
        persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
      ),
    ).thenAnswer((_) => answer());
  }

  LocalAuthException code(LocalAuthExceptionCode c) =>
      LocalAuthException(code: c);

  test('passing the prompt is authenticated', () async {
    stubAuthenticate(() async => true);
    expect(await gate.authenticate('why'), LocalAuthOutcome.authenticated);
  });

  test(
      'allows device PIN as a fallback (biometricOnly off) and keeps the '
      'prompt across a brief backgrounding', () async {
    stubAuthenticate(() async => true);
    await gate.authenticate('why');
    final captured = verify(
      () => auth.authenticate(
        localizedReason: 'why',
        biometricOnly: captureAny(named: 'biometricOnly'),
        persistAcrossBackgrounding:
            captureAny(named: 'persistAcrossBackgrounding'),
      ),
    ).captured;
    // biometricOnly is not passed, so the mock sees null and the plugin
    // default (false) applies.
    expect(captured[0], anyOf(isNull, isFalse));
    expect(captured[1], isTrue);
  });

  test('a false answer fails', () async {
    stubAuthenticate(() async => false);
    expect(await gate.authenticate('why'), LocalAuthOutcome.failed);
  });

  test('cancelling the prompt fails (local_auth 3 throws userCanceled)',
      () async {
    stubAuthenticate(
      () => throw code(LocalAuthExceptionCode.userCanceled),
    );
    expect(await gate.authenticate('why'), LocalAuthOutcome.failed);
  });

  test('no device lock means unavailable (proceed, no hard block)', () async {
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => false);
    expect(await gate.authenticate('why'), LocalAuthOutcome.unavailable);
    verifyNever(
      () => auth.authenticate(
        localizedReason: any(named: 'localizedReason'),
        biometricOnly: any(named: 'biometricOnly'),
        persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
      ),
    );
  });

  test('nothing enrolled, no credentials or no sensor are unavailable',
      () async {
    for (final c in [
      LocalAuthExceptionCode.noCredentialsSet,
      LocalAuthExceptionCode.noBiometricsEnrolled,
      LocalAuthExceptionCode.noBiometricHardware,
      LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable,
    ]) {
      stubAuthenticate(() => throw code(c));
      expect(
        await gate.authenticate('why'),
        LocalAuthOutcome.unavailable,
        reason: c.name,
      );
    }
  });

  test('lockouts are failures (user cannot pass right now)', () async {
    for (final c in [
      LocalAuthExceptionCode.temporaryLockout,
      LocalAuthExceptionCode.biometricLockout,
      LocalAuthExceptionCode.uiUnavailable,
      LocalAuthExceptionCode.unknownError,
    ]) {
      stubAuthenticate(() => throw code(c));
      expect(
        await gate.authenticate('why'),
        LocalAuthOutcome.failed,
        reason: c.name,
      );
    }
  });

  test('a raw platform error is a failure', () async {
    stubAuthenticate(() => throw PlatformException(code: 'channel-error'));
    expect(await gate.authenticate('why'), LocalAuthOutcome.failed);
  });

  test('isAvailable reflects device support or biometrics', () async {
    expect(await gate.isAvailable(), isTrue);
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => false);
    when(() => auth.canCheckBiometrics).thenAnswer((_) async => false);
    expect(await gate.isAvailable(), isFalse);
  });

  test('only an explicit failure blocks the gated action (QR confirm)', () {
    expect(LocalAuthOutcome.authenticated.allowsProceed, isTrue);
    expect(LocalAuthOutcome.unavailable.allowsProceed, isTrue);
    expect(LocalAuthOutcome.failed.allowsProceed, isFalse);
  });
}
