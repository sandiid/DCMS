import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/local_database.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';

final chargerAuditProvider = FutureProvider.family<List<ChargerAuditEntry>, String>(
  (ref, id) => ChargerAuditRepository().forCharger(id),
);

class ChargerAuditEntry {
  const ChargerAuditEntry({
    required this.type,
    required this.timestamp,
    required this.operatorName,
    required this.operatorRole,
    required this.details,
  });

  final String type;
  final String timestamp;
  final String? operatorName;
  final String? operatorRole;
  final String? details;

  String get localTimestamp {
    final parsed = DateTime.tryParse(timestamp)?.toLocal();
    if (parsed == null) return timestamp;
    String two(int number) => number.toString().padLeft(2, '0');
    return '${parsed.year}-${two(parsed.month)}-${two(parsed.day)} '
        '${two(parsed.hour)}:${two(parsed.minute)}';
  }

  String get typeLabel => switch (type) {
        'created' => 'Charger didaftarkan',
        'updated' => 'Data charger diperbarui',
        'ownership_changed' => 'Kepemilikan diubah',
        'location_changed' => 'Lokasi diubah',
        'photo_added' => 'Foto ditambahkan',
        'excel_imported' => 'Didaftarkan melalui Excel',
        _ => type,
      };
}

class ChargerAuditRepository {
  Future<List<ChargerAuditEntry>> forCharger(String chargerId) async {
    if (CloudRuntime.shouldUseCloud) {
      final cloud = const CloudWorkshopRepository();
      final orgId = await cloud.organizationId();
      final rows = await cloud.client.from('charger_events')
          .select('event_type,occurred_at,details,actor_user_id,legacy_operator_name')
          .eq('organization_id', orgId)
          .eq('charger_id', chargerId)
          .order('occurred_at', ascending: false)
          .limit(200);
      return [
        for (final row in rows)
          ChargerAuditEntry(
            type: row['event_type'] as String,
            timestamp: row['occurred_at'] as String,
            details: row['details'] as String?,
            operatorName: row['legacy_operator_name'] as String? ??
                (row['actor_user_id'] is String
                  ? 'Operator Cloud ${(row['actor_user_id'] as String).substring(0, 8)}'
                  : 'Operator lama'),
            operatorRole: null,
          ),
      ];
    }
    final db = await LocalDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT e.event_type, e.occurred_at, e.details,
             o.display_name AS operator_name, o.role AS operator_role
      FROM charger_events e
      LEFT JOIN local_operators o ON o.id = e.operator_id
      WHERE e.charger_id = ?
      ORDER BY e.occurred_at DESC, e.rowid DESC
      LIMIT 200
    ''', [chargerId]);
    return [
      for (final row in rows)
        ChargerAuditEntry(
          type: row['event_type'] as String,
          timestamp: row['occurred_at'] as String,
          details: row['details'] as String?,
          operatorName: row['operator_name'] as String?,
          operatorRole: row['operator_role'] as String?,
        ),
    ];
  }
}
