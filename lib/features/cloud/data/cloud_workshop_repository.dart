import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cloud/cloud_runtime.dart';

/// The operational cloud tenant. The pilot tenant is deliberately excluded.
/// All writes go through a JWT-verified Edge Function and a service-only RPC.
class CloudWorkshopRepository {
  const CloudWorkshopRepository();

  SupabaseClient get client {
    final value = CloudRuntime.client;
    if (value == null) {
      throw StateError(
        'Supabase DCMS belum dikonfigurasi. Jalankan aplikasi dengan dcms.local.json.',
      );
    }
    if (value.auth.currentSession == null) {
      throw StateError('Login Supabase terlebih dahulu melalui Dashboard.');
    }
    return value;
  }

  Future<String> organizationId() async {
    final result = await client
        .from('organization_members')
        .select('organization_id,role,is_active,organizations(name)')
        .eq('is_active', true);
    for (final row in result) {
      final org = row['organizations'];
      if (org is Map && org['name'] == 'DCMS Workshop') {
        return row['organization_id'] as String;
      }
    }
    throw StateError('Akun belum mendapat akses organisasi DCMS Workshop.');
  }

  Future<Map<String, dynamic>> command(
    String action,
    Map<String, dynamic> fields, {
    String? operationId,
  }) async {
    final orgId = await organizationId();
    final response = await client.functions.invoke('workshop-assets', body: {
      'organization_id': orgId,
      'action': action,
      'fields': fields,
      if (operationId != null) 'operation_id': operationId,
    });
    if (response.data is! Map) {
      throw StateError('Respons server DCMS tidak dapat dibaca.');
    }
    final data = Map<String, dynamic>.from(response.data as Map);
    if (response.status < 200 || response.status >= 300 || data['error'] != null) {
      throw StateError(data['error']?.toString() ??
          'Server DCMS menolak permintaan. Periksa koneksi dan hak akses.');
    }
    return data;
  }

  Map<String, Object?> _flatten(Map<String, dynamic> record) {
    final owner = record['owners'];
    final location = record['locations'];
    return <String, Object?>{
      ...record,
      'owner_name': owner is Map ? owner['name'] as String? : null,
      'owner_type': owner is Map ? owner['owner_type'] as String? : null,
      'location_name': location is Map ? location['name'] as String? : null,
      'location_type': location is Map ? location['location_type'] as String? : null,
    };
  }

  Future<List<Map<String, Object?>>> list({String query = ''}) async {
    final orgId = await organizationId();
    final normalized = query.trim().toLowerCase();
    final rows = <Map<String, Object?>>[];
    // Paginate to avoid Supabase's default 1000-row response cap.
    for (var offset = 0; offset < 100000; offset += 500) {
      final batch = await client
          .from('chargers')
          .select('*,owners(name,owner_type),locations(name,location_type)')
          .eq('organization_id', orgId)
          .order('asset_code')
          .range(offset, offset + 499);
      for (final item in batch) {
        final mapped = _flatten(item);
        final searchable = [
          mapped['asset_code'], mapped['brand'], mapped['model'],
          mapped['serial_number'], mapped['owner_name'],
          mapped['location_name'],
        ].join(' ').toLowerCase();
        if (normalized.isEmpty || searchable.contains(normalized)) {
          rows.add(mapped);
        }
      }
      if (batch.length < 500) return rows;
    }
    throw StateError('Jumlah charger melewati batas pembacaan. Hubungi Admin.');
  }

  Future<Map<String, Object?>?> getById(String id) async {
    final orgId = await organizationId();
    final result = await client
        .from('chargers')
        .select('*,owners(name,owner_type),locations(name,location_type)')
        .eq('organization_id', orgId)
        .eq('id', id)
        .maybeSingle();
    return result == null ? null : _flatten(result);
  }

  Future<int> count() async {
    final orgId = await organizationId();
    final rows = await client
        .from('chargers')
        .select('id')
        .eq('organization_id', orgId);
    return rows.length;
  }

  Future<List<Map<String, dynamic>>> catalogs(String kind) async {
    final orgId = await organizationId();
    if (kind != 'owners' && kind != 'locations') {
      throw ArgumentError('Kategori tidak dikenal.');
    }
    final rows = await client.from(kind).select(
      kind == 'owners' ? 'id,name,owner_type' : 'id,name,location_type',
    ).eq('organization_id', orgId).order('name');
    return rows;
  }
}
