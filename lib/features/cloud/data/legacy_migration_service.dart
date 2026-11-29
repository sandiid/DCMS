import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/local_database.dart';
import 'cloud_workshop_repository.dart';

/// One-time, explicitly confirmed migration. It never deletes SQLite rows,
/// renumbers charger IDs or edits existing QR codes.
class LegacyMigrationService {
  const LegacyMigrationService();

  static const tables = <String, String>{
    'owners': 'owners',
    'locations': 'locations',
    'chargers': 'chargers',
    'events': 'charger_events',
    'photos': 'charger_photos',
    'operators': 'local_operators',
    'counters': 'asset_counters',
  };

  Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
    final db = await LocalDatabase.instance.database;
    return db.transaction((tx) async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final entry in tables.entries) {
        result[entry.key] = await tx.query(entry.value);
      }
      return result;
    });
  }

  Future<Map<String, int>> counts() async {
    final snap = await snapshot();
    return {
      for (final entry in snap.entries) entry.key: entry.value.length,
    };
  }

  Future<String?> currentCloudStatus() async {
    final cloud = const CloudWorkshopRepository();
    final orgId = await cloud.organizationId();
    final row = await cloud.client.from('dcms_legacy_migrations')
        .select('status')
        .eq('organization_id', orgId)
        .maybeSingle();
    return row?['status'] as String?;
  }

  Future<LegacyMigrationResult> migrate({
    void Function(int done, int total)? onPhotoProgress,
  }) async {
    const cloud = CloudWorkshopRepository();
    final snapshotRows = await snapshot();
    final client = cloud.client;
    final orgId = await cloud.organizationId();
    final result = await cloud.command('migrate_snapshot', snapshotRows);
    final status = result['status'] as String?;
    if (status != 'pending_photos' && status != 'complete') {
      throw StateError('Server tidak mengonfirmasi snapshot migration.');
    }
    final photos = snapshotRows['photos']!;
    final documents = await getApplicationDocumentsDirectory();
    final root = p.join(documents.path, 'charger_photos');

    for (var index = 0; index < photos.length; index++) {
      final photo = photos[index];
      final photoId = photo['id'] as String;
      final chargerId = photo['charger_id'] as String;
      final relative = photo['relative_path'] as String;
      final local = p.normalize(p.join(root, relative));
      if (!p.isWithin(root, local)) {
        throw StateError('Jalur foto lokal tidak aman. Migration dihentikan.');
      }
      final ext = p.extension(local).toLowerCase();
      const types = <String, String>{
        '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
        '.png': 'image/png', '.webp': 'image/webp', '.heic': 'image/heic',
      };
      final mime = types[ext];
      if (mime == null) {
        throw StateError('Ekstensi foto lama tidak didukung: $photoId');
      }
      final file = File(local);
      if (!await file.exists()) {
        throw StateError('File foto lokal tidak ditemukan: $photoId');
      }
      final size = await file.length();
      if (size < 1 || size > 10 * 1024 * 1024) {
        throw StateError('Ukuran foto lama tidak valid: $photoId');
      }
      final bytes = await file.readAsBytes();
      final checksum = sha256.convert(bytes).toString();
      final storagePath = '$orgId/$chargerId/$photoId$ext';

      // Safe retry after an interrupted upload: verify the pre-existing
      // object really has identical bytes before accepting it as uploaded.
      try {
        await client.storage.from('charger-photos').uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
      } on StorageException {
        final remote = await client.storage.from('charger-photos')
            .download(storagePath);
        if (sha256.convert(remote).toString() != checksum) {
          throw StateError('Foto di cloud memiliki checksum berbeda: $photoId');
        }
      }
      await cloud.command('finalize_legacy_photo', {
        'photo_id': photoId,
        'storage_path': storagePath,
        'sha256': checksum,
      });
      onPhotoProgress?.call(index + 1, photos.length);
    }

    final completed = await cloud.command('complete_legacy', {});
    if (completed['status'] != 'complete') {
      throw StateError('Verifikasi server belum menyelesaikan migrasi.');
    }
    final expected = <String, int>{
      for (final key in ['owners', 'locations', 'chargers', 'events', 'photos'])
        key: snapshotRows[key]!.length,
    };
    for (final entry in expected.entries) {
      final table = entry.key == 'events' ? 'charger_events'
          : entry.key == 'photos' ? 'charger_photos' : entry.key;
      var remoteCount = 0;
      for (var offset = 0; offset < 100000; offset += 500) {
        final batch = await client.from(table).select('id')
            .eq('organization_id', orgId).range(offset, offset + 499);
        remoteCount += batch.length;
        if (batch.length < 500) break;
      }
      if (remoteCount != entry.value) {
        throw StateError(
          'Jumlah ${entry.key} tidak cocok: cloud $remoteCount, '
          'lokal ${entry.value}. SQLite tetap dipertahankan.',
        );
      }
    }
    return LegacyMigrationResult(counts: expected);
  }
}

class LegacyMigrationResult {
  const LegacyMigrationResult({required this.counts});
  final Map<String, int> counts;
}
