import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';
import '../../operators/data/operator_repository.dart';

final assetCatalogRepositoryProvider = Provider<AssetCatalogRepository>(
  (ref) => AssetCatalogRepository(ref.read(operatorSessionProvider)),
);

class AssetCatalogOption {
  const AssetCatalogOption({
    required this.id,
    required this.name,
    required this.type,
  });

  final String id;
  final String name;
  final String type;
}

class AssetCatalogRepository {
  AssetCatalogRepository(this._operatorSession);

  final OperatorSession _operatorSession;

  Future<List<AssetCatalogOption>> owners() =>
      _list(table: 'owners', typeColumn: 'owner_type');

  Future<List<AssetCatalogOption>> locations() =>
      _list(table: 'locations', typeColumn: 'location_type');

  Future<AssetCatalogOption> addOwner({
    required String name,
    required String type,
  }) {
    if (!['company', 'customer'].contains(type)) {
      throw ArgumentError('Jenis kepemilikan tidak valid');
    }
    return _add(table: 'owners', typeColumn: 'owner_type', name: name, type: type);
  }

  Future<AssetCatalogOption> addLocation({
    required String name,
    required String type,
  }) {
    if (!['workshop', 'customer_site', 'internal', 'other'].contains(type)) {
      throw ArgumentError('Jenis lokasi tidak valid');
    }
    return _add(table: 'locations', typeColumn: 'location_type', name: name, type: type);
  }

  Future<List<AssetCatalogOption>> _list({
    required String table,
    required String typeColumn,
  }) async {
    if (CloudRuntime.shouldUseCloud) {
      final rows = await const CloudWorkshopRepository().catalogs(table);
      return [
        for (final row in rows)
          AssetCatalogOption(
            id: row['id'] as String,
            name: row['name'] as String,
            type: row[typeColumn] as String,
          ),
      ];
    }
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(table, orderBy: 'name COLLATE NOCASE ASC');
    return [
      for (final row in rows)
        AssetCatalogOption(
          id: row['id'] as String,
          name: row['name'] as String,
          type: row[typeColumn] as String,
        ),
    ];
  }

  Future<AssetCatalogOption> _add({
    required String table,
    required String typeColumn,
    required String name,
    required String type,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('Nama tidak boleh kosong');
    if (cleanName.length > 100) throw ArgumentError('Nama maksimal 100 karakter');
    if (CloudRuntime.shouldUseCloud) {
      final result = await const CloudWorkshopRepository().command(
        table == 'owners' ? 'add_owner' : 'add_location',
        {'name': cleanName, 'type': type},
      );
      return AssetCatalogOption(
        id: result['id'] as String,
        name: result['name'] as String,
        type: result['type'] as String,
      );
    }

    // Catalog creation changes local business data even before a charger is saved.
    await _operatorSession.requireId();
    final db = await LocalDatabase.instance.database;
    return db.transaction((txn) async {
      // Reuse an existing entry of the same type, ignoring letter case.
      final existing = await txn.query(
        table,
        where: 'name = ? COLLATE NOCASE AND $typeColumn = ?',
        whereArgs: [cleanName, type],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        return AssetCatalogOption(
          id: existing.first['id'] as String,
          name: existing.first['name'] as String,
          type: existing.first[typeColumn] as String,
        );
      }
      final option = AssetCatalogOption(
        id: const Uuid().v4(),
        name: cleanName,
        type: type,
      );
      await txn.insert(table, {
        'id': option.id,
        'name': option.name,
        typeColumn: option.type,
      });
      return option;
    }, exclusive: true);
  }
}
