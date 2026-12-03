import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/routing/app_router.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

/// go_router 18 builds its default pages from material_ui and finds no
/// material_ui MaterialApp in this app, so it would show every web route
/// with no transition. The web router builds Flutter's MaterialPage itself.
void main() {
  test('every web route builds its own page', () {
    final auth = _MockAuthBloc();
    when(() => auth.state).thenReturn(const AuthInitial());
    when(() => auth.stream).thenAnswer((_) => const Stream.empty());
    final router = createWebRouter(auth);
    addTearDown(router.dispose);

    final missing = <String>[];
    void walk(List<RouteBase> routes) {
      for (final route in routes) {
        switch (route) {
          case GoRoute(:final path, :final pageBuilder, :final builder):
            if (pageBuilder == null || builder != null) missing.add(path);
          case ShellRoute(:final pageBuilder, :final builder):
            if (pageBuilder == null || builder != null) missing.add('shell');
          default:
            missing.add('${route.runtimeType}');
        }
        walk(route.routes);
      }
    }

    walk(router.configuration.routes);
    expect(missing, isEmpty);
  });

  testWidgets('a web route shows in Flutter\'s MaterialPage', (tester) async {
    final pages = <String, Page<Object?>?>{};
    Widget screen(String name) => Builder(
          builder: (context) {
            pages[name] = ModalRoute.of(context)?.settings as Page<Object?>?;
            return Text(name);
          },
        );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          name: 'home',
          pageBuilder: (context, state) => webPageFor(state, screen('home')),
        ),
        GoRoute(
          path: '/orders/:orderId',
          pageBuilder: (context, state) => webPageFor(state, screen('order')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/orders/o1?tab=pay');
    await tester.pumpAndSettle();

    expect(find.text('order'), findsOneWidget);
    expect(pages['home'], isA<MaterialPage<void>>());
    final order = pages['order']! as MaterialPage<void>;
    expect(order.arguments, {'orderId': 'o1', 'tab': 'pay'});
    expect(order.restorationId, (order.key! as ValueKey<String>).value);
  });
}
