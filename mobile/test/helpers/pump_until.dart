import 'package:flutter_test/flutter_test.dart';

/// Pumps frames until [condition] holds, at most [maxPumps] times.
///
/// For widget tests whose screen never settles (a running animation) or
/// waits on a stream: instead of a fixed number of timed pumps, the test
/// says what it waits for. Always pumps once, so a tap or an entered text
/// is built. When the condition never holds this falls through, and the
/// expect that follows reports what the screen shows.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxPumps = 100,
}) async {
  var pumps = 0;
  do {
    await tester.pump(const Duration(milliseconds: 20));
    pumps++;
  } while (!condition() && pumps < maxPumps);
}

/// [pumpUntil] at least one widget matches [finder].
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) =>
    pumpUntil(tester, () => finder.evaluate().isNotEmpty);

/// [pumpUntil] no widget matches [finder].
Future<void> pumpUntilGone(WidgetTester tester, Finder finder) =>
    pumpUntil(tester, () => finder.evaluate().isEmpty);
