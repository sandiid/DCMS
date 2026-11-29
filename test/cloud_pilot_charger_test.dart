import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/cloud/data/cloud_pilot_charger_repository.dart';

void main() {
  group('Online pilot charger draft', () {
    test('requires a valid charger brand', () {
      const empty = PilotChargerDraft(brand: '');
      const spaces = PilotChargerDraft(brand: '   ');
      expect(empty.validationError, isNotNull);
      expect(spaces.validationError, isNotNull);
    });

    test('validates voltage/current and rejects NaN', () {
      const negative = PilotChargerDraft(brand: 'Dummy', voltage: '-24');
      const invalid = PilotChargerDraft(brand: 'Dummy', current: 'NaN');
      const zero = PilotChargerDraft(brand: 'Dummy', voltage: '0');
      expect(negative.validationError, isNotNull);
      expect(invalid.validationError, isNotNull);
      expect(zero.validationError, isNotNull);
    });

    test('trims strings and produces stable JSON-ready payload', () {
      const draft = PilotChargerDraft(
        brand: ' Demo Brand  ',
        model: ' Pilot ',
        voltage: '48.5',
        current: '',
      );
      expect(draft.validationError, isNull);
      final fields = draft.toFields();
      expect(fields['brand'], 'Demo Brand');
      expect(fields['model'], 'Pilot');
      expect(fields['voltage'], 48.5);
      expect(fields['current'], isNull);
      expect(fields.containsKey('asset_code'), isFalse);
      expect(fields.containsKey('actor_user_id'), isFalse);
    });

    test('does not truncate user-entered notes', () {
      final tooLong = PilotChargerDraft(
        brand: 'Demo',
        notes: List.filled(2001, 'a').join(),
      );
      expect(tooLong.validationError, isNotNull);
    });
  });

  test('cloud charger result parses server-created identifiers', () {
    final result = CloudPilotChargerResult.fromJson({
      'id': '11111111-1111-4111-8111-111111111111',
      'asset_code': 'CHG-0003',
      'row_version': 1,
      'replayed': true,
    });
    expect(result.assetCode, 'CHG-0003');
    expect(result.replayed, isTrue);
    expect(result.rowVersion, 1);
  });
}
