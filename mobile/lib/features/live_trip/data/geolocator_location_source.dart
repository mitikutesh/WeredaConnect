import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'package:wereda_connect/core/location/location_permission.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/features/live_trip/domain/check_in_rules.dart';
import 'package:wereda_connect/features/live_trip/domain/location_source.dart';

/// Positions from `geolocator` (LT-08). Works on Android and web; only
/// Android runs the foreground service.
///
/// On Android the service is `geolocator_android`'s own
/// `GeolocatorLocationService` (merged from the plugin's manifest with
/// `foregroundServiceType="location"`): it runs while a position stream with
/// a [ForegroundNotificationConfig] is listened to, and shows the
/// notification. The stream is opened from the consent action, while the app
/// is in the foreground, so the "while in use" permission is enough. The
/// stream asks for a low power position about every [backgroundInterval]
/// (cell and wifi, no GPS); each one only wakes the cadence when the phone
/// sleeps, because Dart timers do not run in deep sleep. The check-ins
/// themselves are [currentFix] calls with the medium accuracy setting.
///
/// A stream error (location switched off, permission taken back) ends the
/// stream and with it the service; [isBackgroundRunning] then reads false
/// and the check-in engine starts it again, with a backoff, when the app is
/// visible.
///
/// The notification text cannot change while the service runs: the plugin
/// keeps one position stream, and a new text means cancelling it and
/// listening again, which stops and restarts the service. Android refuses
/// that restart from the background (a pause that runs out), so the text
/// stays the same through a pause.
///
/// The fix, and on web the permission prompt, end within [fixTimeout] here
/// in Dart (FUP-441): `geolocator_web` hands the browser the limit in
/// microseconds where it reads milliseconds (60 seconds become about 16.7
/// hours), and the web check-in engine runs its actions one at a time.
class GeolocatorLocationSource implements LocationSource {
  /// [isWeb] and [fixTimeout] are for tests.
  GeolocatorLocationSource({
    bool? supportsBackground,
    bool isWeb = kIsWeb,
    Duration fixTimeout = CheckInCadence.fixTimeout,
  })  : supportsBackground = supportsBackground ??
            (!isWeb && defaultTargetPlatform == TargetPlatform.android),
        _isWeb = isWeb,
        _fixTimeout = fixTimeout;

  /// How often the foreground service asks for a wake-up position.
  static const backgroundInterval = Duration(minutes: 5);

  @override
  final bool supportsBackground;

  final bool _isWeb;
  final Duration _fixTimeout;

  StreamSubscription<Position>? _subscription;

  /// The answer of the last permission request (FUP-447). Android's
  /// `checkPermission` never says deniedForever: any permission not granted
  /// reads denied, and only a request tells that it was denied for good.
  LocationPermission? _lastRequestAnswer;

  @override
  bool get isBackgroundRunning => _subscription != null;

  @override
  Future<CheckInFix?> currentFix({bool askPermission = false}) async {
    if (!await _canLocate(askPermission: askPermission)) return null;
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: _fixTimeout,
        ),
      ).timeout(_fixTimeout);
      return _toFix(position);
    } on Object catch (e) {
      // Timeout, services switched off, no signal: the caller skips the slot.
      debugPrint('[LiveTrip] no position: $e');
      return null;
    }
  }

  @override
  Future<GpsUnavailableCause> unavailableCause() async {
    try {
      // The web plugin always answers true: there a location switched off
      // reads as no signal.
      if (!await Geolocator.isLocationServiceEnabled()
          .timeout(_causeCheckLimit)) {
        return GpsUnavailableCause.locationOff;
      }
      return switch (
          await Geolocator.checkPermission().timeout(_causeCheckLimit)) {
        // A blocked site on web.
        LocationPermission.deniedForever => GpsUnavailableCause.deniedForever,
        // Android: denied for good only as the last request answered.
        LocationPermission.denied =>
          _lastRequestAnswer == LocationPermission.deniedForever
              ? GpsUnavailableCause.deniedForever
              : GpsUnavailableCause.permissionDenied,
        _ => GpsUnavailableCause.noSignal,
      };
    } on Object catch (e) {
      debugPrint('[LiveTrip] location state unknown: $e');
      return GpsUnavailableCause.noSignal;
    }
  }

  /// How long [unavailableCause] waits for each answer: plugin calls that
  /// read a setting, never a fix.
  static const _causeCheckLimit = Duration(seconds: 2);

  @override
  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } on Object {
      return false;
    }
  }

  @override
  Future<void> startBackground({
    required BackgroundNotice notice,
    required void Function() onWake,
  }) async {
    if (!supportsBackground || _subscription != null) return;
    if (!await _canLocate(askPermission: false)) return;
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.low,
      intervalDuration: backgroundInterval,
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: notice.title,
        notificationText: notice.text,
        notificationChannelName: notice.channel,
        setOngoing: true,
      ),
    );
    _subscription =
        Geolocator.getPositionStream(locationSettings: settings).listen(
      (_) => onWake(),
      onError: (Object e) {
        // cancelOnError: the stream and the service are gone.
        debugPrint('[LiveTrip] position stream failed: $e');
        _subscription = null;
      },
      onDone: () => _subscription = null,
      cancelOnError: true,
    );
  }

  @override
  Future<void> stopBackground() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<bool> _canLocate({required bool askPermission}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && askPermission) {
        permission = await requestLocationPermission(
          isWeb: _isWeb,
          limit: _fixTimeout,
        );
        _lastRequestAnswer = permission;
      }
      return permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
    } on Object catch (e) {
      debugPrint('[LiveTrip] location permission unknown: $e');
      return false;
    }
  }

  static CheckInFix _toFix(Position position) => CheckInFix(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy,
        capturedAt: position.timestamp.toUtc(),
        mocked: position.isMocked,
      );
}
