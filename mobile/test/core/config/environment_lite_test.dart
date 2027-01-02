import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/utils/contact_in_text.dart';

/// WC-281: the `LITE` define. Off by default; when on it forces the Telebirr
/// UI off whatever `ENVIRONMENT` and `TELEBIRR_LIVE` say.
void main() {
  tearDown(() => Environment.debugLiteOverride = null);

  test('a build without the define is not Lite', () {
    expect(Environment.lite, isFalse);
  });

  test('the test override decides, and null hands back to the define', () {
    Environment.debugLiteOverride = true;
    expect(Environment.lite, isTrue);
    Environment.debugLiteOverride = null;
    expect(Environment.lite, isFalse);
  });

  group('Lite is never Telebirr live', () {
    for (final env in ['prod', 'production', 'staging', 'dev', '']) {
      for (final define in [true, false]) {
        test('ENVIRONMENT="$env", TELEBIRR_LIVE=$define', () {
          expect(
            Environment.telebirrLiveFor(env, define: define, lite: true),
            isFalse,
          );
        });
      }
    }

    test('the getter follows the override', () {
      Environment.debugLiteOverride = true;
      expect(Environment.telebirrLive, isFalse);
    });
  });

  group('edition', () {
    test('follows the Lite switch', () {
      expect(Environment.edition, AppEdition.full);
      expect(Environment.appTitle, 'WeredaConnect');
      Environment.debugLiteOverride = true;
      expect(Environment.edition, AppEdition.lite);
      expect(Environment.appTitle, 'WeredaConnect Lite');
    });

    test('the ids are the words /health answers with', () {
      expect(AppEdition.lite.id, 'lite');
      expect(AppEdition.full.id, 'full');
    });

    test('the version label names the edition, the version and the commit', () {
      expect(
        Environment.versionLabelFor(
          AppEdition.lite,
          version: '0.1.0+3',
          sha: '9a12635',
        ),
        'Lite 0.1.0+3 (9a12635)',
      );
      expect(
        Environment.versionLabelFor(
          AppEdition.full,
          version: '0.1.0+3',
          sha: '9a12635',
        ),
        '0.1.0+3 (9a12635)',
      );
    });

    test('a missing part is left out of the label', () {
      String label(
        AppEdition edition, {
        String version = '',
        String sha = '',
      }) =>
          Environment.versionLabelFor(edition, version: version, sha: sha);

      expect(label(AppEdition.lite), 'Lite');
      expect(label(AppEdition.full), isEmpty);
      expect(label(AppEdition.lite, version: ' 1.0.0 '), 'Lite 1.0.0');
      expect(label(AppEdition.full, sha: 'abc1234'), '(abc1234)');
    });

    test('a test run has no version defines, so Lite shows only its name', () {
      Environment.debugLiteOverride = true;
      expect(Environment.versionLabel, 'Lite');
    });
  });

  group('phone numbers in text', () {
    test('the full app refuses them', () {
      expect(refusesContactInText('call 0911234567'), isTrue);
      expect(refusesContactInText('call 0911234567', lite: false), isTrue);
      expect(refusesContactInText('fresh teff'), isFalse);
    });

    test('Lite allows them', () {
      expect(refusesContactInText('call 0911234567', lite: true), isFalse);
      Environment.debugLiteOverride = true;
      expect(refusesContactInText('call 0911234567'), isFalse);
    });
  });
}
