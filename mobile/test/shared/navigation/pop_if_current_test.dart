import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/routing/app_router.dart';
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

      expect(popIfCurrent(screen, 'saved'), isTrue);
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

      expect(popIfCurrent(screen, 'saved'), isTrue);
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

      expect(popIfCurrent(screen, 'saved'), isFalse);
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

  // FUP-687: for a screen that leaves by its own way (the web's router).
  group('routeIsOpen', () {
    testWidgets('while current, and under a route pushed meanwhile',
        (tester) async {
      await pumpScreen(tester);
      expect(routeIsOpen(screen), isTrue);

      await pushThread(tester);

      expect(routeIsOpen(screen), isTrue);
    });

    testWidgets('not once something else closed it', (tester) async {
      await pumpScreen(tester);
      await closeByRoleChange(tester);

      expect(routeIsOpen(screen), isFalse);
    });
  });

  // FUP-687: the web's order detail is a page of the router. Removed or
  // replaced in place under a route pushed over it, the router would put it
  // back on its next build, over that route.
  group('a page of the web router under a route pushed over it', () {
    late GoRouter router;
    late BuildContext page;

    Future<void> pumpPage(WidgetTester tester) async {
      router = GoRouter(
        initialLocation: '/orders',
        routes: [
          ShellRoute(
            pageBuilder: (context, state, child) =>
                webPageFor(state, Scaffold(body: child)),
            routes: [
              GoRoute(
                path: '/orders',
                pageBuilder: (context, state) =>
                    webPageFor(state, const Text('orders')),
              ),
              GoRoute(
                path: '/orders/:orderId',
                pageBuilder: (context, state) => webPageFor(
                  state,
                  Builder(
                    builder: (context) {
                      page = context;
                      return const Text('the order');
                    },
                  ),
                ),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      unawaited(router.push<void>('/orders/o-1'));
      await tester.pumpAndSettle();
      navigator = Navigator.of(page);
      await pushThread(tester);
    }

    /// The router builds its pages again (it does on each auth state).
    Future<void> refresh(WidgetTester tester) async {
      router.refresh();
      await tester.pumpAndSettle();
    }

    testWidgets('popIfCurrent leaves it to the router', (tester) async {
      await pumpPage(tester);

      expect(popIfCurrent(page), isFalse);
      await tester.pumpAndSettle();
      await refresh(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('thread'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('the order'), findsOneWidget);
      expect(router.state.matchedLocation, '/orders/o-1');
    });

    testWidgets('pushReplacementIfCurrent leaves it to the router',
        (tester) async {
      await pumpPage(tester);

      pushReplacementIfCurrent(page, payment());
      await tester.pumpAndSettle();
      await refresh(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('thread'), findsOneWidget);
      expect(find.text('payment', skipOffstage: false), findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('the order'), findsOneWidget);
      expect(router.state.matchedLocation, '/orders/o-1');
    });
  });
}
