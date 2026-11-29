import 'package:supabase_flutter/supabase_flutter.dart';

/// Online-only sandbox flow. Never writes SQLite and never accepts asset_code,
/// charger id, created_by or organization role from the client.
class CloudPilotChargerRepository {
  const CloudPilotChargerRepository(this.client);

  final SupabaseClient client;

  Future<CloudPilotChargerResult> create({
    required String organizationId,
    required String operationId,
    required PilotChargerDraft draft,
  }) async {
    if (client.auth.currentSession == null) {
      throw StateError('Login Supabase diperlukan.');
    }
    final validation = draft.validationError;
    if (validation != null) throw ArgumentError(validation);
    final response = await client.functions.invoke(
      'pilot-create-charger',
      body: {
        'organization_id': organizationId,
        'operation_id': operationId,
        'fields': draft.toFields(),
      },
    );
    if (response.data is! Map) {
      throw StateError('Respons backend registrasi charger tidak valid.');
    }
    final data = Map<String, dynamic>.from(response.data as Map);
    if (response.status < 200 || response.status >= 300 ||
        data['error'] != null) {
      throw StateError(data['error']?.toString() ??
          'Registrasi ditolak oleh backend.');
    }
    return CloudPilotChargerResult.fromJson(data);
  }
}

/// The payload stays the same across retries with a single operation_id.
class PilotChargerDraft {
  const PilotChargerDraft({
    required this.brand,
    this.model = '',
    this.serialNumber = '',
    this.chargerType = '',
    this.voltage = '',
    this.current = '',
    this.notes = '',
  });

  final String brand;
  final String model;
  final String serialNumber;
  final String chargerType;
  final String voltage;
  final String current;
  final String notes;

  String? get validationError {
    if (brand.trim().isEmpty || brand.trim().length > 160) {
      return 'Merk wajib diisi, maksimal 160 karakter.';
    }
    if (model.trim().length > 160 || serialNumber.trim().length > 160 ||
        chargerType.trim().length > 80 || notes.trim().length > 2000) {
      return 'Panjang model, serial, tipe atau catatan melebihi batas.';
    }
    for (final field in [voltage, current]) {
      if (field.trim().isNotEmpty) {
        final parsed = double.tryParse(field.trim());
        if (parsed == null || !parsed.isFinite || parsed <= 0 ||
            parsed > 999999999.999) {
          return 'Tegangan dan arus harus berupa angka positif.';
        }
      }
    }
    return null;
  }

  Map<String, dynamic> toFields() => {
        'brand': brand.trim(),
        'model': model.trim(),
        'serial_number': serialNumber.trim(),
        'charger_type': chargerType.trim(),
        'voltage': voltage.trim().isEmpty ? null : double.parse(voltage.trim()),
        'current': current.trim().isEmpty ? null : double.parse(current.trim()),
        'notes': notes.trim(),
      };
}

class CloudPilotChargerResult {
  const CloudPilotChargerResult({
    required this.id,
    required this.assetCode,
    required this.rowVersion,
    required this.replayed,
  });

  final String id;
  final String assetCode;
  final int rowVersion;
  final bool replayed;

  factory CloudPilotChargerResult.fromJson(Map<String, dynamic> data) {
    final id = data['id'];
    final assetCode = data['asset_code'];
    final version = data['row_version'];
    if (id is! String || id.isEmpty ||
        assetCode is! String || !assetCode.startsWith('CHG-') ||
        version is! num) {
      throw const FormatException('Identitas charger cloud tidak valid.');
    }
    return CloudPilotChargerResult(
      id: id,
      assetCode: assetCode,
      rowVersion: version.toInt(),
      replayed: data['replayed'] == true,
    );
  }
}
