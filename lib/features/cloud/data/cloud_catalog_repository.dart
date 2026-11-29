import 'package:supabase_flutter/supabase_flutter.dart';

/// Cloud reads are limited by Supabase RLS; this class has no mutation methods.
/// The local SQLite repository remains the source of all existing app writes.
class CloudCatalogRepository {
  const CloudCatalogRepository(this.client);

  final SupabaseClient client;

  Future<List<CloudMembership>> listMemberships() async {
    final result = await client
        .from('organization_members')
        .select('organization_id,role,is_active,organizations(name)')
        .eq('is_active', true)
        .order('organization_id');
    return result
        .map((row) => CloudMembership.fromJson(row))
        .toList(growable: false);
  }

  Future<List<CloudCharger>> listChargers(String organizationId) async {
    if (organizationId.isEmpty) throw ArgumentError('Organisasi belum dipilih.');
    final result = await client
        .from('chargers')
        .select('id,asset_code,brand,model,serial_number')
        .eq('organization_id', organizationId)
        .order('asset_code')
        .limit(250);
    return result
        .map((row) => CloudCharger.fromJson(row))
        .toList(growable: false);
  }
}

class CloudMembership {
  const CloudMembership({
    required this.organizationId,
    required this.organizationName,
    required this.role,
  });

  final String organizationId;
  final String organizationName;
  final String role;

  factory CloudMembership.fromJson(Map<String, dynamic> data) {
    final organization = data['organizations'];
    final name = organization is Map ? organization['name'] : null;
    return CloudMembership(
      organizationId: data['organization_id'] as String,
      organizationName: name is String && name.isNotEmpty
          ? name
          : 'Organisasi terverifikasi',
      role: data['role'] as String,
    );
  }

  String get roleLabel => switch (role) {
        'admin' => 'Admin',
        'supervisor' => 'Supervisor',
        'technician' => 'Teknisi',
        _ => role,
      };
}

class CloudCharger {
  const CloudCharger({
    required this.id,
    required this.assetCode,
    required this.brand,
    required this.model,
    required this.serialNumber,
  });

  final String id;
  final String assetCode;
  final String brand;
  final String? model;
  final String? serialNumber;

  factory CloudCharger.fromJson(Map<String, dynamic> data) => CloudCharger(
        id: data['id'] as String,
        assetCode: data['asset_code'] as String,
        brand: data['brand'] as String,
        model: data['model'] as String?,
        serialNumber: data['serial_number'] as String?,
      );
}
