import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/shared/navigation/role_navigation.dart';

/// WC-281: Lite has no deliveries and no payments, for any role, in the bar,
/// the sidebar, the account sheet or the web routes.
void main() {
  group('Lite', () {
    for (final role in UserRole.values) {
      test('${role.name}: no Deliveries, no Payments', () {
        final all = [
          ...tabsForRole(role, lite: true),
          ...sidebarExtrasForRole(role, lite: true),
        ];
        expect(all, isNot(contains(RoleTab.deliveries)));
        expect(all, isNot(contains(RoleTab.payments)));
        final routes = webRoutesForRole(role, lite: true);
        expect(routes, isNot(contains('/deliveries')));
        expect(routes, isNot(contains('/payments')));
        expect(routes, contains(landingRouteForRole(role, lite: true)));
        expect(tabsForRole(role, lite: true), hasLength(3));
        expect(all.toSet(), hasLength(all.length));
      });
    }

    test('the bars', () {
      expect(tabsForRole(UserRole.farmer, lite: true), const [
        RoleTab.home,
        RoleTab.myCrops,
        RoleTab.orders,
      ]);
      expect(tabsForRole(UserRole.trucker, lite: true), const [
        RoleTab.home,
        RoleTab.myTrips,
        RoleTab.messages,
      ]);
      expect(tabsForRole(UserRole.buyer, lite: true), const [
        RoleTab.market,
        RoleTab.orders,
        RoleTab.messages,
      ]);
    });

    test('a buyer lands on the Market and can still open all trips', () {
      expect(landingRouteForRole(UserRole.buyer, lite: true), '/find-crops');
      expect(
        sidebarExtrasForRole(UserRole.buyer, lite: true),
        contains(RoleTab.findTrips),
      );
      expect(webRoutesForRole(UserRole.buyer, lite: true), contains('/trips'));
    });

    test('role visibility: no market for sellers, no trips for a farmer', () {
      final farmer = [
        ...tabsForRole(UserRole.farmer, lite: true),
        ...sidebarExtrasForRole(UserRole.farmer, lite: true),
      ];
      expect(farmer, isNot(contains(RoleTab.market)));
      expect(farmer, isNot(contains(RoleTab.myTrips)));
      expect(farmer, isNot(contains(RoleTab.findTrips)));
      expect(
        webRoutesForRole(UserRole.farmer, lite: true),
        isNot(contains('/trips')),
      );
      final trucker = [
        ...tabsForRole(UserRole.trucker, lite: true),
        ...sidebarExtrasForRole(UserRole.trucker, lite: true),
      ];
      expect(trucker, isNot(contains(RoleTab.market)));
      expect(trucker, isNot(contains(RoleTab.myCrops)));
      expect(trucker, isNot(contains(RoleTab.orders)));
    });

    test('everyone reaches Messages', () {
      for (final role in UserRole.values) {
        expect(
          [
            ...tabsForRole(role, lite: true),
            ...sidebarExtrasForRole(role, lite: true),
          ],
          contains(RoleTab.messages),
        );
      }
    });

    test('the default follows Environment.lite', () {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      expect(
        tabsForRole(UserRole.buyer),
        tabsForRole(UserRole.buyer, lite: true),
      );
      expect(roleTabIndex(UserRole.trucker, RoleTab.messages), 2);
      expect(roleTabIndex(UserRole.trucker, RoleTab.deliveries), isNull);
    });
  });
}
