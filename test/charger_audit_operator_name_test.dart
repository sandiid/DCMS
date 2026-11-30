import 'package:dcms/features/chargers/data/charger_audit_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Cloud audit shows operator display name and local timestamp', () {
    final entry = ChargerAuditRepository.fromCloudEvent({
      'event_type': 'created',
      'occurred_at': '2026-11-30T13:54:00Z',
      'details': 'Registered via DCMS Cloud',
      'operator_name': 'Teknisi Contoh',
    });

    expect(entry.operatorName, 'Teknisi Contoh');
    expect(entry.operatorName, isNot(contains('Operator Cloud')));
    expect(entry.typeLabel, 'Charger didaftarkan');
    expect(entry.details, 'Registered via DCMS Cloud');
  });

  test('Cloud audit never invents a name from a user ID', () {
    expect(
      () => ChargerAuditRepository.fromCloudEvent({
        'event_type': 'updated',
        'occurred_at': '2026-11-30T13:54:00Z',
        'actor_user_id': '11111111-1111-4111-8111-111111111111',
      }),
      throwsFormatException,
    );
  });

  test('Missing actor name is rendered as an explicit server fallback', () {
    final entry = ChargerAuditRepository.fromCloudEvent({
      'event_type': 'photo_added',
      'occurred_at': '2026-11-30T13:54:00Z',
      'operator_name': 'Nama operator belum diatur',
    });
    expect(entry.operatorName, 'Nama operator belum diatur');
  });

  test('Cloud audit rejects blank name and invalid response timestamps', () {
    expect(
      () => ChargerAuditRepository.fromCloudEvent({
        'event_type': 'created',
        'occurred_at': '2026-11-30T13:54:00Z',
        'operator_name': '   ',
      }),
      throwsFormatException,
    );
    expect(
      () => ChargerAuditRepository.fromCloudEvent({
        'event_type': 'created',
        'occurred_at': null,
        'operator_name': 'Operator Terdaftar',
      }),
      throwsFormatException,
    );
  });
}
