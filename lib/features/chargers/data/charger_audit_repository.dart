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
  /// Maps the already authorized server response into presentation data.
  /// No UUID prefix is exposed to users as a surrogate operator name.
  static ChargerAuditEntry fromCloudEvent(Map<String, dynamic> row) {
    final name = row['operator_name'];
    if (row['event_type'] is! String || row['occurred_at'] is! String ||
        name is! String || name.trim().isEmpty) {
      throw const FormatException('Data riwayat operator cloud tidak valid.');
    }
    return ChargerAuditEntry(
      type: row['event_type'] as String,
      timestamp: row['occurred_at'] as String,
      details: row['details'] as String?,
      operatorName: name.trim(),
      operatorRole: null,
    );
  }

  Future<List<ChargerAuditEntry>> forCharger(String chargerId) async {
    if (CloudRuntime.shouldUseCloud) {
      const cloud = CloudWorkshopRepository();
      final orgId = await cloud.organizationId();
      // The audited server checks the signed-in Workshop membership, charger
      // ownership and event actors before returning profile display names.
      // profiles is self-only under RLS, so a direct client join is invalid.
      final response = await cloud.client.functions.invoke(
        'workshop-audit',
        body: {
          'organization_id': orgId,
          'charger_id': chargerId,
        },
      );
      if (response.status < 200 || response.status >= 300) {
        final serverData = response.data;
        final description = serverData is Map
            ? serverData['error']?.toString()
            : null;
        throw StateError(description ?? 'Gagal memuat nama operator.');
      }
      if (response.data is! Map) {
        throw const FormatException('Respons riwayat cloud tidak valid.');
      }
      final events = (response.data as Map)['events'];
      if (events is! List) {
        throw const FormatException('Daftar riwayat cloud tidak valid.');
      }
      return [
        for (final entry in events)
          if (entry is Map)
            fromCloudEvent(Map<String, dynamic>.from(entry))
          else
            throw const FormatException('Format event cloud tidak valid.'),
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
