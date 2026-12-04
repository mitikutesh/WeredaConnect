import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/shared/navigation/pop_if_current.dart';

/// FUP-624: a screen or dialog closes itself only while its route is the
/// current one.
void main() {
  late NavigatorState navigator;
  late BuildContext screen;
  String? result;

  Future<void> pumpScreen(WidgetTester tester) async {
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            navigator = Navigator.of(context);
            return const Text('home');
          },
        ),
      ),
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<String>(
          builder: (context) {
            screen = context;
            return const Text('screen');
          },
        ),
      ).then((value) => result = value),
    );
    await tester.pumpAndSettle();
    expect(find.text('screen'), findsOneWidget);
  }

  testWidgets('closes its own route with the result while it is current',
      (tester) async {
    await pumpScreen(tester);

    popIfCurrent(screen, 'saved');
    await tester.pumpAndSettle();

    expect(find.text('screen'), findsNothing);
    expect(find.text('home'), findsOneWidget);
    expect(result, 'saved');
  });

  testWidgets('closes nothing while a dialog is over its route',
      (tester) async {
    await pumpScreen(tester);
    unawaited(
      showDialog<void>(
        context: screen,
        builder: (_) => const AlertDialog(content: Text('dialog')),
      ),
    );
    await tester.pumpAndSettle();

    popIfCurrent(screen, 'saved');
    await tester.pumpAndSettle();

    expect(find.text('dialog'), findsOneWidget);
    expect(find.text('screen', skipOffstage: false), findsOneWidget);
    expect(result, isNull);
  });

  testWidgets(
      'closed by another during its closing animation, it closes nothing '
      'under it', (tester) async {
    await pumpScreen(tester);
    navigator.popUntil((route) => route.isFirst);
    await tester.pump();
    // Still mounted: the closing animation runs.
    expect(screen.mounted, isTrue);

    popIfCurrent(screen, 'saved');
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
    expect(result, isNull);
  });
}
