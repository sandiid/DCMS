import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';
import '../domain/charger_condition.dart';

/// Queries audited workflow records without changing charger data or
/// introducing a second, potentially contradictory status column.
class ChargerConditionRepository {
  const ChargerConditionRepository();

  /// Supabase reads stay scoped to the authenticated DCMS Workshop tenant.
  /// Failures propagate: a cloud read error must NOT appear as "Belum di test".
  Future<Map<String, ChargerCondition>> forChargers(
    Iterable<String> ids,
  ) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return {};
    if (!CloudRuntime.shouldUseCloud) {
      // Legacy SQLite has no M3 inspection/workflow records.
      return {for (final id in unique) id: ChargerCondition.untested};
    }

    const cloud = CloudWorkshopRepository();
    final org = await cloud.organizationId();
    final inspections = <String, List<Map<String, dynamic>>>{};
    final repairs = <String, List<Map<String, dynamic>>>{};
    final shortages = <String, List<Map<String, dynamic>>>{};
    final assets = <String, Map<String, dynamic>>{};
    final readiness = <String, Map<String, dynamic>>{};

    void group(
      Map<String, List<Map<String, dynamic>>> target,
      List<Map<String, dynamic>> items,
    ) {
      for (final item in items) {
        final id = item['charger_id']?.toString();
        if (id == null) continue;
        target.putIfAbsent(id, () => []).add(item);
      }
    }

    // Keep GET URLs bounded even when the Workshop grows.
    const chunkSize = 100;
    for (var start = 0; start < unique.length; start += chunkSize) {
      final stop = start + chunkSize < unique.length
          ? start + chunkSize
          : unique.length;
      final idsChunk = unique.sublist(start, stop);
      final result = await Future.wait([
        _fetch('charger_inspections',
            'charger_id,id,result,inspected_at,compatibility_confirmed',
            org, idsChunk),
        _fetch('charger_readiness', 'charger_id,status', org, idsChunk),
        _fetch('charger_repairs', 'charger_id,status,updated_at',
            org, idsChunk),
        _fetch('component_shortages', 'charger_id,status', org, idsChunk),
        cloud.client.from('chargers')
            .select('id,owners(owner_type),locations(location_type)')
            .eq('organization_id', org).inFilter('id', idsChunk),
      ]);
      group(inspections, result[0]);
      for (final item in result[1]) {
        final id = item['charger_id']?.toString();
        if (id != null) readiness[id] = item;
      }
      group(repairs, result[2]);
      group(shortages, result[3]);
      for (final item in result[4]) {
        assets[item['id'].toString()] = item;
      }
    }

    return {
      for (final id in unique)
        id: ChargerConditionResolver.resolve(ChargerConditionEvidence(
          inspections: inspections[id] ?? const [],
          repairs: repairs[id] ?? const [],
          shortages: shortages[id] ?? const [],
          readiness: readiness[id],
          ownerType: (assets[id]?['owners'] as Map?)?['owner_type'] as String?,
          locationType: (assets[id]?['locations'] as Map?)?['location_type'] as String?,
        )),
    };
  }

  Future<ChargerCondition> forCharger(String id) async =>
      (await forChargers([id]))[id]!;

  Future<List<Map<String, dynamic>>> _fetch(
    String table,
    String columns,
    String organization,
    List<String> chargerIds,
  ) async {
    const cloud = CloudWorkshopRepository();
    final items = <Map<String, dynamic>>[];
    // Pagination prevents silent Supabase 1,000-row truncation.
    for (var offset = 0; offset < 10000; offset += 500) {
      var query = cloud.client
          .from(table)
          .select(columns)
          .eq('organization_id', organization)
          .inFilter('charger_id', chargerIds)
          .order('charger_id');
      if (table != 'charger_readiness') {
        query = query.order('id');
      }
      final batch = await query.range(offset, offset + 499);
      items.addAll(batch);
      if (batch.length < 500) return items;
    }
    throw StateError(
      'Riwayat $table terlalu banyak untuk memuat kondisi charger '
      'dengan aman. Hubungi Admin.',
    );
  }
}
