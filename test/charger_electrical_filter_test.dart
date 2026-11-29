import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/chargers/domain/charger_electrical_filter.dart';

void main() {
  final chargers = <Map<String, Object?>>[
    {'asset_code': 'CHG-0001', 'voltage': 48, 'current': 100},
    {'asset_code': 'CHG-0002', 'voltage': 48.0, 'current': 120.5},
    {'asset_code': 'CHG-0003', 'voltage': 80, 'current': 100},
    {'asset_code': 'CHG-0004', 'voltage': null, 'current': 100},
    {'asset_code': 'CHG-0005', 'voltage': '48', 'current': '100.0'},
    {'asset_code': 'CHG-0006', 'voltage': 48, 'current': null},
  ];

  List<String> codes(ChargerElectricalFilter filter) => filter
      .apply(chargers)
      .map((row) => row['asset_code']! as String)
      .toList();

  test('empty electrical filter returns all chargers', () {
    expect(codes(const ChargerElectricalFilter()), hasLength(6));
  });

  test('can filter by Volt only including decimal and numeric text', () {
    expect(
      codes(const ChargerElectricalFilter(voltage: '48')),
      ['CHG-0001', 'CHG-0002', 'CHG-0005', 'CHG-0006'],
    );
    expect(
      codes(const ChargerElectricalFilter(voltage: '48,0')),
      ['CHG-0001', 'CHG-0002', 'CHG-0005', 'CHG-0006'],
    );
  });

  test('can filter by Ampere only with decimal comma input', () {
    expect(
      codes(const ChargerElectricalFilter(current: '120,5')),
      ['CHG-0002'],
    );
    expect(
      codes(const ChargerElectricalFilter(current: '100')),
      ['CHG-0001', 'CHG-0003', 'CHG-0004', 'CHG-0005'],
    );
  });

  test('combined Volt and Ampere are AND criteria', () {
    expect(
      codes(const ChargerElectricalFilter(voltage: '48', current: '100')),
      ['CHG-0001', 'CHG-0005'],
    );
    expect(
      codes(const ChargerElectricalFilter(voltage: '80', current: '120')),
      isEmpty,
    );
  });

  test('invalid, zero and negative inputs never show unrestricted data', () {
    for (final invalid in ['abc', '0', '-48', '1.2.3', 'NaN', 'Infinity']) {
      final filter = ChargerElectricalFilter(voltage: invalid);
      expect(filter.isValid, isFalse, reason: 'Volt: $invalid');
      expect(filter.apply(chargers), isEmpty);
    }
    expect(
      const ChargerElectricalFilter(current: '-1').invalidCurrent,
      isTrue,
    );
  });

  test('copyWith updates independent fields and reset clears filters', () {
    const voltage = ChargerElectricalFilter(voltage: '48');
    final combined = voltage.copyWith(current: '100');
    expect(voltage.current, isEmpty);
    expect(combined.isActive, isTrue);
    expect(combined.description, contains('Volt'));
    expect(combined.description, contains('Ampere'));
    expect(const ChargerElectricalFilter().isActive, isFalse);
  });
}
