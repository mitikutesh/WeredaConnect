import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:wereda_connect/core/routing/app_router.dart';
import 'package:wereda_connect/features/order/presentation/open_order_detail.dart';

/// FUP-687: the order detail leaves on its own answers (accepted, rejected,
/// cancelled), and the paid payment puts the order's detail in its place.
/// Both act on their own route only: one a role change closed meanwhile
/// leaves nothing under it, and opens nothing for the new role.
void main() {
  late NavigatorState navigator;
  late BuildContext screen;

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            navigator = Navigator.of(context);
            return const Text('orders');
          },
        ),
      ),
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (context) {
            screen = context;
            return const Text('the order');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Closes it as a role change does; it is still mounted for its closing
  /// animation.
  Future<void> closeByRoleChange(WidgetTester tester) async {
    navigator.popUntil((route) => route.isFirst);
    await tester.pump();
    expect(screen.mounted, isTrue);
  }

  group('leaveOrderDetail', () {
    testWidgets('back to the page under it', (tester) async {
      await pumpScreen(tester);

      expect(leaveOrderDetail(screen), isTrue);
      await tester.pumpAndSettle();

      expect(find.text('the order'), findsNothing);
      expect(find.text('orders'), findsOneWidget);
    });

    testWidgets(
        'under a route pushed meanwhile: it closes in place, that one stays',
        (tester) async {
      await pumpScreen(tester);
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Text('thread')),
        ),
      );
      await tester.pumpAndSettle();

      expect(leaveOrderDetail(screen), isTrue);
      await tester.pumpAndSettle();

      expect(find.text('thread'), findsOneWidget);
      expect(find.text('the order', skipOffstage: false), findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('orders'), findsOneWidget);
    });

    testWidgets('closed by a role change: it closes nothing under it',
        (tester) async {
      await pumpScreen(tester);
      await closeByRoleChange(tester);

      expect(leaveOrderDetail(screen), isTrue);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('orders'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    });

    group('the web page of an order opened by its address', () {
      late GoRouter router;

      Future<void> pumpPage(WidgetTester tester) async {
        Page<void> text(GoRouterState state, String label) =>
            webPageFor(state, Text(label));
        router = GoRouter(
          initialLocation: '/orders/o-1',
          routes: [
            ShellRoute(
              pageBuilder: (context, state, child) =>
                  webPageFor(state, Scaffold(body: child)),
              routes: [
                GoRoute(
                  path: '/',
                  pageBuilder: (context, state) => text(state, 'landing'),
                ),
                GoRoute(
                  path: '/orders',
                  pageBuilder: (context, state) => text(state, 'orders'),
                ),
                GoRoute(
                  path: '/orders/:orderId',
                  pageBuilder: (context, state) => webPageFor(
                    state,
                    Builder(
                      builder: (context) {
                        screen = context;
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
        await tester.pumpAndSettle();
        expect(find.text('the order'), findsOneWidget);
      }

      testWidgets('no page under it: the Orders tab', (tester) async {
        await pumpPage(tester);

        expect(leaveOrderDetail(screen), isTrue);
        await tester.pumpAndSettle();

        expect(find.text('orders'), findsOneWidget);
        expect(router.state.matchedLocation, '/orders');
      });

      testWidgets(
          'under a route pushed over it: it stays, for its screen to read '
          'the order again', (tester) async {
        await pumpPage(tester);
        unawaited(
          Navigator.of(screen).push(
            MaterialPageRoute<void>(builder: (_) => const Text('thread')),
          ),
        );
        await tester.pumpAndSettle();

        expect(leaveOrderDetail(screen), isFalse);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('thread'), findsOneWidget);
        Navigator.of(screen).pop();
        await tester.pumpAndSettle();
        expect(find.text('the order'), findsOneWidget);
        expect(router.state.matchedLocation, '/orders/o-1');
      });

      testWidgets(
          'taken away by a role change (the landing of the new role): it '
          'stays there', (tester) async {
        await pumpPage(tester);
        router.go('/');
        await tester.pump();
        expect(screen.mounted, isTrue);

        leaveOrderDetail(screen);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('landing'), findsOneWidget);
        expect(router.state.matchedLocation, '/');
      });
    });
  });

  group('replaceWithOrderDetail', () {
    testWidgets(
        'from a payment a role change closed: nothing in the place of the '
        'page under it', (tester) async {
      await pumpScreen(tester);
      await closeByRoleChange(tester);

      // No OrderBloc above it: a replace would fail to read it.
      replaceWithOrderDetail(screen, 'o-1');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('orders'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    });
  });
}
