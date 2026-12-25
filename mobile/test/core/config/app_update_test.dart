import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:wereda_connect/core/config/app_update.dart';
import 'package:wereda_connect/core/config/environment.dart';

/// A browser that records what [reloadLatestApp] asked of it.
class _FakeHost implements AppReloadHost {
  _FakeHost({
    this.online = true,
    this.workerUpdated = true,
    this.codeFetched = true,
  });

  @override
  final bool online;
  final bool workerUpdated;
  final bool codeFetched;
  final calls = <String>[];

  @override
  Future<bool> updateServiceWorker() async {
    calls.add('worker');
    return workerUpdated;
  }

  @override
  Future<bool> refetchAppCode() async {
    calls.add('code');
    return codeFetched;
  }

  @override
  void reload() => calls.add('reload');
}

/// FUP-75, WC-280: how the web banner's "Reload page" gets the latest app,
/// and where the phone's "Update" goes.
void main() {
  group('reloadLatestApp', () {
    test('offline: nothing is asked of the browser', () async {
      final host = _FakeHost(online: false);

      expect(await reloadLatestApp(host), isFalse);
      expect(host.calls, isEmpty);
    });

    test('the worker first, then the code, then the reload', () async {
      final host = _FakeHost();

      expect(await reloadLatestApp(host), isTrue);
      expect(host.calls, ['worker', 'code', 'reload']);
    });

    test('a worker update that failed or did not finish: no reload', () async {
      final host = _FakeHost(workerUpdated: false);

      expect(await reloadLatestApp(host), isFalse);
      expect(host.calls, ['worker']);
    });

    test('the code could not be fetched: no reload', () async {
      final host = _FakeHost(codeFetched: false);

      expect(await reloadLatestApp(host), isFalse);
      expect(host.calls, ['worker', 'code']);
    });
  });

  test('off the web there is no page to reload', () async {
    expect(await reloadLatestWebApp(), isFalse);
  });

  // WC-280 AC-6: the APK address follows the build's environment.
  group('AppDownload', () {
    for (final (environment, url) in [
      (
        AppEnvironment.development,
        'https://dev.weredaconnect.com/downloads/weredaconnect.apk',
      ),
      (
        AppEnvironment.staging,
        'https://staging.weredaconnect.com/downloads/weredaconnect.apk',
      ),
      (
        AppEnvironment.production,
        'https://www.weredaconnect.com/downloads/weredaconnect.apk',
      ),
    ]) {
      test('${environment.name}: $url', () {
        expect(AppDownload.apkUrlFor(environment).toString(), url);
      });
    }

    test('no address is a Play Store address', () {
      for (final environment in AppEnvironment.values) {
        final url = AppDownload.apkUrlFor(environment);
        expect(url.host, isNot(contains('play.google')));
        expect(url.scheme, 'https');
        expect(url.path, AppDownload.apkPath);
      }
    });

    // Tests run without an ENVIRONMENT define: a development build.
    test('this build: the development address', () {
      expect(
        AppDownload.apkUrl.toString(),
        'https://dev.weredaconnect.com/downloads/weredaconnect.apk',
      );
    });
  });

  // WC-280 AC-5, AC-8: the phone hands the APK to the browser.
  group('openAppDownload', () {
    test('opens the APK outside the app', () async {
      final opened = <(Uri, LaunchMode)>[];

      final result = await openAppDownload(
        launch: (url, {mode = LaunchMode.platformDefault}) async {
          opened.add((url, mode));
          return true;
        },
      );

      expect(result, isTrue);
      expect(opened, [
        (
          Uri.parse(
            'https://dev.weredaconnect.com/downloads/weredaconnect.apk',
          ),
          LaunchMode.externalApplication,
        ),
      ]);
    });

    test('nothing can open it: false', () async {
      final result = await openAppDownload(
        launch: (url, {mode = LaunchMode.platformDefault}) async => false,
      );

      expect(result, isFalse);
    });

    test('the launch throws: false, nothing escapes', () async {
      final result = await openAppDownload(
        launch: (url, {mode = LaunchMode.platformDefault}) =>
            throw StateError('no browser'),
      );

      expect(result, isFalse);
    });
  });
}
