import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';
import '../../operators/data/operator_repository.dart';
import '../domain/charger_import_review.dart';

final chargerImportRepositoryProvider = Provider<ChargerImportRepository>(
  (ref) => ChargerImportRepository(ref.read(operatorSessionProvider)),
);

class ChargerImportResult {
  const ChargerImportResult({
    required this.inserted,
    required this.skippedDuplicates,
  });

  final int inserted;
  final int skippedDuplicates;
}

class ChargerImportRepository {
  ChargerImportRepository(this._operatorSession);

  final OperatorSession _operatorSession;

  /// Commit is atomic. Duplicate fingerprints are rechecked INSIDE the
  /// transaction, so the preview cannot insert a known duplicate silently.
  Future<ChargerImportResult> importRows(
    List<ChargerImportDraft> rows, {String? operationId}
  ) async {
    if (CloudRuntime.shouldUseCloud) {
      if (rows.isEmpty || rows.length > 500) {
        throw ArgumentError('Pilih 1 sampai 500 baris.');
      }
      final payload = [
        for (final row in rows)
          {
            'brand': row.brand.trim(),
            'model': row.model.trim(),
            'serial_number': row.serialNumber.trim(),
            'charger_type': row.chargerType.trim(),
            'voltage': row.voltage,
            'current': row.current,
            'notes': row.notes.trim(),
          },
      ];
      final result = await const CloudWorkshopRepository().command(
        'import_xlsx',
        payload,
        operationId: operationId ?? const Uuid().v4(),
      );
      return ChargerImportResult(
        inserted: (result['inserted'] as num).toInt(),
        skippedDuplicates: (result['skipped_duplicates'] as num).toInt(),
      );
    }
    if (rows.isEmpty || rows.length > 500) {
      throw ArgumentError('Pilih 1 sampai 500 baris valid.');
    }
    final operatorId = await _operatorSession.requireId();
    final db = await LocalDatabase.instance.database;
    return db.transaction((txn) async {
      final existing = await txn.query('chargers',
        columns: ['brand', 'model', 'serial_number', 'voltage', 'current']);
      final seen = <String>{};
      for (final row in existing) {
        final key = ChargerImportDraft.fingerprintExisting(row);
        if (key != null) seen.add(key);
      }

      final counterRows =
          await txn.rawQuery('SELECT COALESCE(MAX(seq), 0) AS last_seq FROM asset_counters');
      var counter = (counterRows.first['last_seq'] as int?) ?? 0;
      var inserted = 0;
      var skipped = 0;
      final now = DateTime.now().toUtc().toIso8601String();

      for (final draft in rows) {
        if (draft.brand.trim().isEmpty ||
            (draft.voltage != null && (!draft.voltage!.isFinite || draft.voltage! <= 0)) ||
            (draft.current != null && (!draft.current!.isFinite || draft.current! <= 0))) {
          throw ArgumentError('Baris ${draft.rowNumber} tidak valid.');
        }
        final key = draft.identity;
        if (key != null && !seen.add(key)) {
          skipped++;
          continue;
        }

        counter++;
        await txn.insert('asset_counters', {'seq': counter});
        final id = const Uuid().v4();
        final code = 'CHG-${counter.toString().padLeft(4, '0')}';
        await txn.insert('chargers', {
          'id': id,
          'asset_code': code,
          'owner_id': null,
          'location_id': null,
          'brand': draft.brand.trim(),
          'model': draft.model.trim().isEmpty ? null : draft.model.trim(),
          'serial_number': draft.serialNumber.trim().isEmpty
              ? null : draft.serialNumber.trim(),
          'charger_type': draft.chargerType,
          'voltage': draft.voltage,
          'current': draft.current,
          'notes': draft.notes.trim().isEmpty ? null : draft.notes.trim(),
          'created_at': now,
          'updated_at': now,
        });
        await txn.insert('charger_events', {
          'id': const Uuid().v4(),
          'charger_id': id,
          'event_type': 'excel_imported',
          'operator_id': operatorId,
          'occurred_at': now,
          'details': 'Registered via XLSX import from row ${draft.rowNumber}',
        });
        inserted++;
      }
      return ChargerImportResult(
        inserted: inserted,
        skippedDuplicates: skipped,
      );
    }, exclusive: true);
  }
}
