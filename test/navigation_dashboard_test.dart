import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/app/navigation_rules.dart';
import 'package:dcms/features/dashboard/presentation/dashboard_screen.dart';

void main() {
  group('DCMS login-first route guard', () {
    test('guests always land on login instead of dashboard', () {
      expect(dcmsRouteRedirect(
        path: '/', cloudReady: true, signedIn: false,
      ), '/login');
      expect(dcmsRouteRedirect(
        path: '/chargers/asset-id', cloudReady: true, signedIn: false,
      ), '/login');
      expect(dcmsRouteRedirect(
        path: '/workshop/parts', cloudReady: true, signedIn: false,
      ), '/login');
    });

    test('guest can activate invitation without prior login', () {
      expect(dcmsRouteRedirect(
        path: '/cloud/activate', cloudReady: true, signedIn: false,
      ), isNull);
      expect(dcmsRouteRedirect(
        path: '/cloud/activate', cloudReady: true, signedIn: true,
      ), isNull);
    });

    test('signed-in account goes straight to Dashboard', () {
      expect(dcmsRouteRedirect(
        path: '/login', cloudReady: true, signedIn: true,
      ), '/');
      expect(dcmsRouteRedirect(
        path: '/', cloudReady: true, signedIn: true,
      ), isNull);
    });

    test('unconfigured builds show setup instead of SQLite fallback', () {
      expect(dcmsRouteRedirect(
        path: '/', cloudReady: false, signedIn: false,
      ), '/setup');
      expect(dcmsRouteRedirect(
        path: '/setup', cloudReady: false, signedIn: false,
      ), isNull);
    });
  });

  group('Persistent bottom navigation', () {
    test('matches root and nested routes to the correct tab', () {
      expect(dcmsTabForPath('/'), 0);
      expect(dcmsTabForPath('/chargers'), 1);
      expect(dcmsTabForPath('/chargers/some-uuid/workflow'), 1);
      expect(dcmsTabForPath('/chargers/labels'), 1);
      expect(dcmsTabForPath('/scan'), 2);
      expect(dcmsTabForPath('/workshop/parts'), 3);
      expect(dcmsTabForPath('/account'), 4);
      expect(dcmsTabForPath('/cloud'), 4);
      expect(dcmsTabForPath('/legacy/migrate'), 4);
      expect(dcmsTabForPath('/workshop/pending'), 4);
    });
  });

  group('Dashboard metrics from real rows', () {
    test('computes charger brands and open shortage quantities', () {
      final summary = DcmsDashboardSummary.fromRows(
        [
          {'brand': 'MICRO POWER'},
          {'brand': 'MICRO POWER'},
          {'brand': 'ETRON'},
        ],
        [
          {'status': 'open', 'required_quantity': 4},
          {'status': 'ordered', 'required_quantity': 3},
          {'status': 'resolved', 'required_quantity': 10},
        ],
      );
      expect(summary.totalChargers, 3);
      expect(summary.brandCount, 2);
      expect(summary.brandTotals.first.name, 'MICRO POWER');
      expect(summary.brandTotals.first.count, 2);
      expect(summary.openShortages, 2);
      expect(summary.requiredParts, 7);
    });

    test('empty data shows zero, never made-up demo counts', () {
      final summary = DcmsDashboardSummary.fromRows([], []);
      expect(summary.totalChargers, 0);
      expect(summary.brandCount, 0);
      expect(summary.openShortages, 0);
      expect(summary.requiredParts, 0);
    });
  });
}
