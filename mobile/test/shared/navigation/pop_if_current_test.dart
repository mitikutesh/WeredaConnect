import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/navigation/pop_if_current.dart';

import '../../helpers/self_closing_after_await.dart';

/// FUP-624: a screen or dialog closes, or puts another screen in its place,
/// only for its own route: at once while it is current, in place while a
/// route pushed meanwhile is over it, and not at all once something else
/// closed it.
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

  /// Pushes a route over the screen, as the message banner's tap does.
  Future<void> pushThread(WidgetTester tester) async {
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Text('thread')),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Closes the screen as a role change does; it is still mounted for its
  /// closing animation.
  Future<void> closeByRoleChange(WidgetTester tester) async {
    navigator.popUntil((route) => route.isFirst);
    await tester.pump();
    expect(screen.mounted, isTrue);
  }

  MaterialPageRoute<String> payment() =>
      MaterialPageRoute<String>(builder: (_) => const Text('payment'));

  group('popIfCurrent', () {
    testWidgets('closes its own route with the result while it is current',
        (tester) async {
      await pumpScreen(tester);

      popIfCurrent(screen, 'saved');
      await tester.pumpAndSettle();

      expect(find.text('screen'), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(result, 'saved');
    });

    testWidgets(
        'under a route pushed meanwhile, removes its own route in place and '
        'keeps that one', (tester) async {
      await pumpScreen(tester);
      await pushThread(tester);

      popIfCurrent(screen, 'saved');
      await tester.pumpAndSettle();

      expect(find.text('thread'), findsOneWidget);
      expect(find.text('screen', skipOffstage: false), findsNothing);
      expect(result, 'saved');
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    });

    testWidgets(
        'closed by another during its closing animation, it closes nothing '
        'under it', (tester) async {
      await pumpScreen(tester);
      await closeByRoleChange(tester);

      popIfCurrent(screen, 'saved');
      await tester.pumpAndSettle();

      expect(find.text('home'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
      expect(result, isNull);
    });
  });

  group('pushReplacementIfCurrent', () {
    testWidgets('puts the new route in its place while it is current',
        (tester) async {
      await pumpScreen(tester);

      pushReplacementIfCurrent(screen, payment());
      await tester.pumpAndSettle();

      expect(find.text('screen'), findsNothing);
      expect(find.text('payment'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets(
        'under a route pushed meanwhile, puts it in its own place and keeps '
        'that one on top', (tester) async {
      await pumpScreen(tester);
      await pushThread(tester);

      pushReplacementIfCurrent(screen, payment());
      await tester.pumpAndSettle();

      expect(find.text('thread'), findsOneWidget);
      expect(find.text('screen', skipOffstage: false), findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('payment'), findsOneWidget);
    });

    testWidgets(
        'closed by another during its closing animation, it replaces '
        'nothing under it', (tester) async {
      await pumpScreen(tester);
      await closeByRoleChange(tester);

      pushReplacementIfCurrent(screen, payment());
      await tester.pumpAndSettle();

      expect(find.text('payment'), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    });
  });

  // The appeal dialog sends with Cancel off and its back and barrier
  // blocked (PopScope while sending). A thread opened over it from the
  // message banner meanwhile must not leave it stuck behind that thread.
  testWidgets(
      'an appeal answered under a thread opened meanwhile closes, the '
      'thread stays', (tester) async {
    final appeal = SelfClosingAfterAwait(UserRole.farmer);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              navigator = Navigator.of(context);
              return appeal.opener('open');
            },
          ),
        ),
      ),
    );
    await appeal.openAndSend(tester, 'open');
    await pushThread(tester);

    appeal.answer();
    await tester.pumpAndSettle();

    expect(find.text('thread'), findsOneWidget);
    expect(find.byKey(const Key('reputation_appeal_dialog')), findsNothing);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(appeal.shown, findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
  });
}
