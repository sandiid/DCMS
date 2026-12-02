import 'package:dcms/features/chargers/domain/charger_condition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> inspection(
    String result, {
    String at = '2026-11-30T09:00:00Z',
  }) => {
    'id': at,
    'result': result,
    'inspected_at': at,
    'compatibility_confirmed': result == 'pass',
  };

  const ready = {'status': 'ready_for_use'};
  const openRepair = {'status': 'in_progress'};
  const openShortage = {'status': 'open'};

  test('every status has one stable key and one requested label', () {
    expect(ChargerCondition.values.map((x) => x.label), [
      'Belum di test',
      'Normal siap pakai',
      'Normal tapi kurang part',
      'Rusak/butuh repair',
      'Normal, Di Rental Customer',
    ]);
    expect(ChargerCondition.values.map((x) => x.key).toSet().length, 5);
  });

  test('rental requires company ownership, customer location and readiness', () {
    for (final owner in ['company', 'customer']) {
      for (final location in ['workshop', 'customer_site']) {
        expect(ChargerConditionResolver.resolve(ChargerConditionEvidence(
          inspections: [inspection('pass')],
          readiness: ready,
          ownerType: owner,
          locationType: location,
        )), owner == 'company' && location == 'customer_site'
            ? ChargerCondition.rentalCustomer : ChargerCondition.ready);
      }
    }
    expect(ChargerConditionResolver.resolve(ChargerConditionEvidence(
      inspections: [inspection('pass')],
      readiness: ready,
      ownerType: 'company',
      locationType: 'customer_site',
      repairs: [openRepair],
    )), ChargerCondition.needsRepair);
    expect(ChargerConditionResolver.resolve(ChargerConditionEvidence(
      inspections: [inspection('pass')],
      ownerType: 'company',
      locationType: 'customer_site',
    )), ChargerCondition.untested);
  });

  test('no inspection defaults to Belum di test', () {
    expect(ChargerConditionResolver.resolve(
      const ChargerConditionEvidence(),
    ), ChargerCondition.untested);
  });

  test('PASS alone does NOT grant normal siap pakai', () {
    final info = ChargerConditionEvidence(
      inspections: [inspection('pass')],
    );
    expect(ChargerConditionResolver.resolve(info),
        ChargerCondition.untested);
  });

  test('PASS plus supervisor-approved readiness grants ready', () {
    final info = ChargerConditionEvidence(
      inspections: [inspection('pass')],
      readiness: ready,
    );
    expect(ChargerConditionResolver.resolve(info), ChargerCondition.ready);
  });

  test('PASS plus open shortage gives normal but missing parts', () {
    final info = ChargerConditionEvidence(
      inspections: [inspection('pass')],
      readiness: ready,
      shortages: [openShortage],
    );
    expect(ChargerConditionResolver.resolve(info),
        ChargerCondition.missingParts);
  });

  test('FAIL or repair takes precedence over stale READY/shortage', () {
    expect(ChargerConditionResolver.resolve(ChargerConditionEvidence(
      inspections: [inspection('fail')],
      readiness: ready,
      shortages: [openShortage],
    )), ChargerCondition.needsRepair);

    expect(ChargerConditionResolver.resolve(ChargerConditionEvidence(
      inspections: [inspection('pass')],
      readiness: ready,
      repairs: [openRepair],
      shortages: [openShortage],
    )), ChargerCondition.needsRepair);
  });

  test('newest inspection governs condition, not historical PASS', () {
    final info = ChargerConditionEvidence(
      inspections: [
        inspection('pass', at: '2026-11-29T09:00:00Z'),
        inspection('incomplete', at: '2026-11-30T09:00:00Z'),
      ],
      readiness: ready,
    );
    expect(ChargerConditionResolver.resolve(info),
        ChargerCondition.untested);
  });

  test('completed repair after latest PASS requires retest', () {
    final info = ChargerConditionEvidence(
      inspections: [inspection('pass')],
      readiness: ready,
      repairs: [{
        'status': 'completed',
        'updated_at': '2026-11-30T10:00:00Z',
      }],
    );
    expect(ChargerConditionResolver.resolve(info),
        ChargerCondition.untested);
    final withShortage = ChargerConditionEvidence(
      inspections: [inspection('pass')],
      repairs: [{
        'status': 'completed',
        'updated_at': '2026-11-30T10:00:00Z',
      }],
      shortages: [openShortage],
    );
    expect(ChargerConditionResolver.resolve(withShortage),
        ChargerCondition.untested);
  });

  test('resolved shortage and completed old repairs allow READY', () {
    final info = ChargerConditionEvidence(
      inspections: [inspection('pass')],
      readiness: ready,
      repairs: [{
        'status': 'completed',
        'updated_at': '2026-11-29T11:00:00Z',
      }],
      shortages: [const {'status': 'resolved'}],
    );
    expect(ChargerConditionResolver.resolve(info), ChargerCondition.ready);
  });

  test('missing or malformed condition is never silently called untested', () {
    expect(() => ChargerCondition.fromKey(null), throwsStateError);
    expect(() => ChargerCondition.fromKey('unexpected'), throwsStateError);
  });

  test('condition filter is exact and combines with existing lists', () {
    final rows = <Map<String, Object?>>[
      {'id': 'a', 'condition': 'ready'},
      {'id': 'b', 'condition': 'missing_parts'},
      {'id': 'c', 'condition': 'untested'},
    ];
    expect(ChargerConditionResolver.applyFilter(rows, ChargerCondition.ready),
        [rows.first]);
    expect(ChargerConditionResolver.applyFilter(rows, null), rows);
  });
}
