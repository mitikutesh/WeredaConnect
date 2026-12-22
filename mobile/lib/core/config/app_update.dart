import 'package:url_launcher/url_launcher.dart';

import 'package:wereda_connect/core/config/environment.dart';

// Stub off the web; the browser reload only on web. Keeps dart:js_interop
// out of the mobile build.
import 'package:wereda_connect/core/config/app_reload_stub.dart'
    if (dart.library.html) 'package:wereda_connect/core/config/app_reload_web.dart'
    as impl;

/// Where the Android app is downloaded from (FUP-75, WC-280).
///
/// The release workflow publishes the latest APK on the website of each
/// environment. The phone hands its address to the browser, which downloads
/// it; the user opens the file to install it. There is no store listing.
class AppDownload {
  AppDownload._();

  /// The path of the latest APK on every environment's website.
  static const String apkPath = '/downloads/weredaconnect.apk';

  /// The website host of [environment].
  static String hostFor(AppEnvironment environment) => switch (environment) {
        AppEnvironment.development => 'dev.weredaconnect.com',
        AppEnvironment.staging => 'staging.weredaconnect.com',
        AppEnvironment.production => 'www.weredaconnect.com',
      };

  /// The latest APK of [environment].
  static Uri apkUrlFor(AppEnvironment environment) =>
      Uri.https(hostFor(environment), apkPath);

  /// The latest APK of this build's environment ([Environment.current]).
  static Uri get apkUrl => apkUrlFor(Environment.current);
}

/// Opens [url] (by default [AppDownload.apkUrl]) outside the app, in the
/// browser, which downloads the APK; true when something opened it.
/// Offline or with nothing to open it, nothing changes and it is false.
Future<bool> openAppDownload({
  Uri? url,
  Future<bool> Function(Uri url, {LaunchMode mode}) launch = _launch,
}) async {
  try {
    return await launch(
      url ?? AppDownload.apkUrl,
      mode: LaunchMode.externalApplication,
    );
  } on Object {
    return false;
  }
}

Future<bool> _launch(Uri url, {LaunchMode mode = LaunchMode.platformDefault}) =>
    launchUrl(url, mode: mode);

/// Web: reloads the page with the latest deployed app ([reloadLatestApp]);
/// false when it could not, and then nothing changed. Off the web it does
/// nothing and returns false.
Future<bool> reloadLatestWebApp() => impl.reloadLatestWebAppImpl();

/// What the browser offers [reloadLatestApp]. The web build implements it
/// with `package:web`; tests fake it.
abstract interface class AppReloadHost {
  /// What the browser says about the network (`navigator.onLine`).
  bool get online;

  /// Asks the service worker that controls the page, if there is one, for a
  /// newer app, and waits until a newer worker is active. True when there is
  /// no worker, nothing newer, or the newer one is active; false when the
  /// check failed (offline) or the newer worker did not finish in time.
  Future<bool> updateServiceWorker();

  /// Fetches `main.dart.js` past the browser cache; true on a 2xx answer.
  Future<bool> refetchAppCode();

  /// Reloads the page.
  void reload();
}

/// Reloads the page with the latest deployed web app, in two steps, because
/// the app's code can be held in two places:
///
/// - A Flutter caching service worker (the default of the Flutter that CI
///   builds the web app with) answers `main.dart.js` from its own cache,
///   whatever the page asks. Only a newer worker brings the new code: its
///   install downloads the app past the browser cache. So the page asks its
///   worker to update and waits until the newer one is active.
/// - The browser cache keeps `main.dart.js` for a year (`immutable` in
///   `deploy-webapp.yml`, and its name never changes). Fetching it with
///   `cache: 'reload'` stores the fresh copy for the reload to run.
///
/// Offline, or when either step fails, nothing is reloaded and nothing cached
/// is dropped, so the app keeps running and still starts offline: false.
Future<bool> reloadLatestApp(AppReloadHost host) async {
  if (!host.online) return false;
  if (!await host.updateServiceWorker()) return false;
  if (!await host.refetchAppCode()) return false;
  host.reload();
  return true;
}
