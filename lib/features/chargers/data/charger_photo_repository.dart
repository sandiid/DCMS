import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:crypto/crypto.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';

import '../../../core/database/local_database.dart';
import '../../operators/data/operator_repository.dart';

final chargerPhotoRepositoryProvider = Provider<ChargerPhotoRepository>(
  (ref) => ChargerPhotoRepository(ref.read(operatorSessionProvider)),
);

class ChargerPhoto {
  const ChargerPhoto({
    required this.id,
    required this.file,
    required this.createdAt,
    required this.source,
  });

  final String id;
  final File file;
  final String createdAt;
  final String source;
}

class ChargerPhotoRepository {
  ChargerPhotoRepository(this._operatorSession);

  final OperatorSession _operatorSession;

  Future<Directory> _root() async {
    final base = await getApplicationDocumentsDirectory();
    return Directory(p.join(base.path, 'charger_photos'));
  }

  Future<List<ChargerPhoto>> forCharger(String chargerId) async {
    if (CloudRuntime.shouldUseCloud) {
      final cloud = const CloudWorkshopRepository();
      final orgId = await cloud.organizationId();
      final client = cloud.client;
      final rows = await client.from('charger_photos')
          .select('id,storage_path,source,created_at')
          .eq('organization_id', orgId)
          .eq('charger_id', chargerId)
          .order('created_at', ascending: false);
      final cache = Directory(p.join(
        (await getTemporaryDirectory()).path, 'dcms_cloud_photo_cache',
      ));
      await cache.create(recursive: true);
      final photos = <ChargerPhoto>[];
      for (final row in rows) {
        final storagePath = row['storage_path'] as String?;
        if (storagePath == null) continue;
        final id = row['id'] as String;
        final ext = p.extension(storagePath);
        final destination = File(p.join(cache.path, '$id$ext'));
        if (!await destination.exists()) {
          final content = await client.storage.from('charger-photos').download(storagePath);
          await destination.writeAsBytes(content, flush: true);
        }
        photos.add(ChargerPhoto(
          id: id,
          file: destination,
          createdAt: row['created_at'] as String,
          source: row['source'] as String,
        ));
      }
      return photos;
    }
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(
      'charger_photos',
      where: 'charger_id = ?',
      whereArgs: [chargerId],
      orderBy: 'created_at DESC',
    );
    final root = await _root();
    return [
      for (final row in rows)
        ChargerPhoto(
          id: row['id'] as String,
          file: File(p.join(root.path, row['relative_path'] as String)),
          createdAt: row['created_at'] as String,
          source: row['source'] as String,
        ),
    ];
  }

  Future<void> add({
    required String chargerId,
    required XFile selected,
    required ImageSource source,
  }) async {
    if (CloudRuntime.shouldUseCloud) {
      final cloud = const CloudWorkshopRepository();
      final orgId = await cloud.organizationId();
      final client = cloud.client;
      final length = await selected.length();
      if (length <= 0 || length > 10 * 1024 * 1024) {
        throw StateError('Ukuran foto harus antara 1 byte dan 10 MB.');
      }
      final ext = p.extension(selected.path).toLowerCase();
      const types = <String, String>{
        '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
        '.png': 'image/png', '.webp': 'image/webp', '.heic': 'image/heic',
      };
      final contentType = types[ext];
      if (contentType == null) throw StateError('Format foto tidak didukung.');
      final id = const Uuid().v4();
      final storagePath = '$orgId/$chargerId/$id$ext';
      final bytes = await selected.readAsBytes();
      final checksum = sha256.convert(bytes).toString();
      await client.storage.from('charger-photos').uploadBinary(
        storagePath, bytes,
        fileOptions: FileOptions(contentType: contentType, upsert: false),
      );
      await cloud.command('add_photo', {
        'charger_id': chargerId,
        'photo_id': id,
        'storage_path': storagePath,
        'source': source.name,
        'sha256': checksum,
      });
      return;
    }
    final operatorId = await _operatorSession.requireId();
    final length = await selected.length();
    if (length > 10 * 1024 * 1024) {
      throw StateError('Foto lebih dari 10 MB. Pilih foto lain.');
    }
    final ext = p.extension(selected.path).toLowerCase();
    const supported = ['.jpg', '.jpeg', '.png', '.webp', '.heic'];
    if (!supported.contains(ext)) {
      throw StateError('Format foto tidak didukung: $ext');
    }
    final id = const Uuid().v4();
    final relative = p.join(chargerId, '$id$ext');
    final destination = File(p.join((await _root()).path, relative));
    try {
      await destination.parent.create(recursive: true);
      await selected.saveTo(destination.path);
      final db = await LocalDatabase.instance.database;
      await db.transaction((txn) async {
        final exists = await txn.query(
          'chargers', columns: ['id'], where: 'id = ?', whereArgs: [chargerId], limit: 1,
        );
        if (exists.isEmpty) throw StateError('Charger tidak ditemukan');
        final now = DateTime.now().toUtc().toIso8601String();
        await txn.insert('charger_photos', {
          'id': id, 'charger_id': chargerId, 'relative_path': relative,
          'source': source.name, 'created_at': now,
        });
        await txn.insert('charger_events', {
          'id': const Uuid().v4(), 'charger_id': chargerId,
          'event_type': 'photo_added', 'operator_id': operatorId,
          'occurred_at': now,
          'details': 'Photo added from ${source.name}',
        });
      });
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }
}
