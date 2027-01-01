import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/auth/fayda_callback_links.dart';
import 'package:wereda_connect/core/config/environment.dart';

/// WC-281: a Lite build has no Fayda step. The Android manifest still
/// registers `weredaconnect://fayda-callback`, so the app must take no
/// callback from it.
void main() {
  tearDown(() => Environment.debugLiteOverride = null);

  test('Lite listens for no Fayda callback', () async {
    Environment.debugLiteOverride = true;

    expect(await faydaCallbackLinks().isEmpty, isTrue);
  });
}
