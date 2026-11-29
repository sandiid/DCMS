import 'package:dcms/features/chargers/presentation/charger_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Volt and Ampere fields combine and reset on Charger page',
      (tester) async {
    final assets = <Map<String, Object?>>[
      {
        'id': 'asset-1',
        'asset_code': 'CHG-0001',
        'brand': 'Brand A',
        'voltage': 48,
        'current': 100,
      },
      {
        'id': 'asset-2',
        'asset_code': 'CHG-0002',
        'brand': 'Brand B',
        'voltage': 48,
        'current': 120,
      },
      {
        'id': 'asset-3',
        'asset_code': 'CHG-0003',
        'brand': 'Brand C',
        'voltage': 80,
        'current': 100,
      },
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chargerListProvider.overrideWith((ref) async => assets),
        ],
        child: const MaterialApp(home: ChargerListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3 charger'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));

    await tester.enterText(find.byType(TextField).at(1), '48');
    await tester.pump();
    expect(find.text('2 charger'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(2), '100');
    await tester.pump();
    expect(find.text('1 charger'), findsOneWidget);

    await tester.ensureVisible(find.text('Reset Filter'));
    await tester.tap(find.text('Reset Filter'));
    await tester.pump();
    expect(find.text('3 charger'), findsOneWidget);
  });
}
