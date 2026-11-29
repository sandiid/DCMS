import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/local_database.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';
import '../../operators/data/operator_repository.dart';

final chargerRepositoryProvider = Provider<ChargerRepository>(
  (ref) => ChargerRepository(ref.read(operatorSessionProvider)),
);

class ChargerRepository {
  ChargerRepository(this._operatorSession);

  final OperatorSession _operatorSession;

  Future<List<Map<String, Object?>>> list({String query = ''}) async {
    if (CloudRuntime.shouldUseCloud) return const CloudWorkshopRepository().list(query: query);
    final db = await LocalDatabase.instance.database;
    final term = query.trim();
    const baseSql = '''
      SELECT c.*, o.name AS owner_name, o.owner_type AS owner_type,
             l.name AS location_name, l.location_type AS location_type
      FROM chargers c
      LEFT JOIN owners o ON o.id = c.owner_id
      LEFT JOIN locations l ON l.id = c.location_id
    ''';
    if (term.isEmpty) {
      return db.rawQuery('$baseSql ORDER BY c.asset_code ASC');
    }
    final pattern = '%$term%';
    return db.rawQuery('''
      $baseSql
      WHERE c.asset_code LIKE ? OR c.brand LIKE ?
         OR c.model LIKE ? OR c.serial_number LIKE ?
         OR o.name LIKE ? OR l.name LIKE ?
      ORDER BY c.asset_code ASC
    ''', List.filled(6, pattern));
  }

  Future<int> count() async {
    if (CloudRuntime.shouldUseCloud) return const CloudWorkshopRepository().count();
    final db = await LocalDatabase.instance.database;
    final rows = await db.rawQuery('SELECT COUNT(*) AS total FROM chargers');
    return (rows.first['total'] as int?) ?? 0;
  }

  Future<Map<String, Object?>?> getById(String id) async {
    if (CloudRuntime.shouldUseCloud) return const CloudWorkshopRepository().getById(id);
    final db = await LocalDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT c.*, o.name AS owner_name, o.owner_type AS owner_type,
             l.name AS location_name, l.location_type AS location_type
      FROM chargers c
      LEFT JOIN owners o ON o.id = c.owner_id
      LEFT JOIN locations l ON l.id = c.location_id
      WHERE c.id = ? LIMIT 1
    ''', [id]);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> update({
    required String id,
    required String brand,
    required String model,
    required String serialNumber,
    required String chargerType,
    required double? voltage,
    required double? current,
    required String notes,
    String? ownerId,
    String? locationId,
    int? expectedRowVersion,
  }) async {
    if (CloudRuntime.shouldUseCloud) {
      if (expectedRowVersion == null) {
        throw StateError('Versi charger belum dimuat; buka ulang halaman edit.');
      }
      await const CloudWorkshopRepository().command('update', {
        'id': id,
        'expected_row_version': expectedRowVersion,
        'brand': brand,
        'model': model,
        'serial_number': serialNumber,
        'charger_type': chargerType,
        'voltage': voltage,
        'current': current,
        'notes': notes,
        'owner_id': ownerId,
        'location_id': locationId,
      });
      return;
    }
    if (brand.trim().isEmpty) throw ArgumentError('Merk wajib diisi');
    if (voltage != null && (!voltage.isFinite || voltage <= 0)) throw ArgumentError('Tegangan tidak valid');
    if (current != null && (!current.isFinite || current <= 0)) throw ArgumentError('Arus tidak valid');
    final operatorId = await _operatorSession.requireId();
    final db = await LocalDatabase.instance.database;
    await db.transaction((txn) async {
      final previous = await txn.query('chargers', where: 'id = ?', whereArgs: [id], limit: 1);
      if (previous.isEmpty) throw StateError('Charger tidak ditemukan');
      final values = <String, Object?>{
        'brand': brand.trim(), 'model': model.trim().isEmpty ? null : model.trim(),
        'serial_number': serialNumber.trim().isEmpty ? null : serialNumber.trim(),
        'charger_type': chargerType, 'voltage': voltage, 'current': current,
        'notes': notes.trim().isEmpty ? null : notes.trim(),
        'owner_id': ownerId,
        'location_id': locationId,
      };
      final changed = values.keys.where((key) => previous.first[key] != values[key]).toList();
      if (changed.isEmpty) return;
      final now = DateTime.now().toUtc().toIso8601String();
      await txn.update('chargers', {...values, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
      await txn.insert('charger_events', {
        'id': const Uuid().v4(), 'charger_id': id, 'event_type': 'updated',
        'operator_id': operatorId,
        'occurred_at': now, 'details': 'Updated fields: ${changed.join(', ')}',
      });
      if (changed.contains('owner_id')) {
        await txn.insert('charger_events', {
          'id': const Uuid().v4(),
          'charger_id': id,
          'event_type': 'ownership_changed',
          'operator_id': operatorId,
          'occurred_at': now,
          'details': 'From ${previous.first['owner_id'] ?? 'unassigned'} to ${ownerId ?? 'unassigned'}',
        });
      }
      if (changed.contains('location_id')) {
        await txn.insert('charger_events', {
          'id': const Uuid().v4(),
          'charger_id': id,
          'event_type': 'location_changed',
          'operator_id': operatorId,
          'occurred_at': now,
          'details': 'From ${previous.first['location_id'] ?? 'unassigned'} to ${locationId ?? 'unassigned'}',
        });
      }
    });
  }

  Future<String> create({
    required String brand,
    required String model,
    required String serialNumber,
    required String chargerType,
    required double? voltage,
    required double? current,
    required String notes,
    String? ownerId,
    String? locationId,
    String? operationId,
  }) async {
    if (CloudRuntime.shouldUseCloud) {
      final result = await const CloudWorkshopRepository().command('create', {
        'brand': brand,
        'model': model,
        'serial_number': serialNumber,
        'charger_type': chargerType,
        'voltage': voltage,
        'current': current,
        'notes': notes,
        'owner_id': ownerId,
        'location_id': locationId,
      }, operationId: operationId ?? const Uuid().v4());
      final assetCode = result['asset_code'];
      if (assetCode is! String) {
        throw StateError('Server tidak mengembalikan kode aset.');
      }
      return assetCode;
    }
    if (brand.trim().isEmpty) throw ArgumentError('Merk wajib diisi');
    if (voltage != null && (!voltage.isFinite || voltage <= 0)) throw ArgumentError('Tegangan tidak valid');
    if (current != null && (!current.isFinite || current <= 0)) throw ArgumentError('Arus tidak valid');
    final operatorId = await _operatorSession.requireId();
    final db = await LocalDatabase.instance.database;
    return db.transaction((txn) async {
      // Serialized SQLite transaction prevents duplicate codes on this device.
      final result = await txn.rawQuery('SELECT COALESCE(MAX(seq), 0) AS last_seq FROM asset_counters');
      final next = ((result.first['last_seq'] as int?) ?? 0) + 1;
      await txn.insert('asset_counters', {'seq': next});
      final code = 'CHG-${next.toString().padLeft(4, '0')}';
      final id = const Uuid().v4();
      final now = DateTime.now().toUtc().toIso8601String();
      await txn.insert('chargers', {
        'id': id, 'asset_code': code, 'brand': brand.trim(),
        'model': model.isEmpty ? null : model,
        'serial_number': serialNumber.isEmpty ? null : serialNumber,
        'charger_type': chargerType, 'voltage': voltage, 'current': current,
        'notes': notes.trim().isEmpty ? null : notes.trim(),
        'owner_id': ownerId, 'location_id': locationId,
        'created_at': now, 'updated_at': now,
      });
      await txn.insert('charger_events', {
        'id': const Uuid().v4(), 'charger_id': id,
        'event_type': 'created', 'operator_id': operatorId,
        'occurred_at': now,
        'details': 'Charger registered on this device',
      });
      return code;
    }, exclusive: true);
  }
}
