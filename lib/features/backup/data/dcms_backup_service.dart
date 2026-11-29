import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database.dart';

final backupServiceProvider = Provider<DcmsBackupService>(
  (ref) => DcmsBackupService(),
);

class BackupPreview {
  const BackupPreview({
    required this.filePath,
    required this.createdAt,
    required this.chargers,
    required this.photos,
    required this.owners,
    required this.locations,
    required this.operators,
  });

  final String filePath;
  final String createdAt;
  final int chargers;
  final int photos;
  final int owners;
  final int locations;
  final int operators;
}

class _ParsedBackup {
  const _ParsedBackup({required this.tables, required this.preview});

  final Map<String, List<Map<String, Object?>>> tables;
  final BackupPreview preview;
}

/// M1 single-device backup; ZIP archives are NOT encrypted or authenticated.
class DcmsBackupService {
  static const _format = 'dcms-local-backup';
  static const _formatVersion = 2;
  static const _maxZipBytes = 512 * 1024 * 1024;
  static const _maxPhotoBytes = 10 * 1024 * 1024;
  static const _maxManifestBytes = 8 * 1024 * 1024;

  static const _columns = <String, List<String>>{
    'owners': ['id', 'name', 'owner_type'],
    'locations': ['id', 'name', 'location_type'],
    'chargers': [
      'id', 'asset_code', 'owner_id', 'location_id', 'brand', 'model',
      'serial_number', 'charger_type', 'voltage', 'current', 'notes',
      'created_at', 'updated_at',
    ],
    'charger_events': [
      'id', 'charger_id', 'event_type', 'operator_id', 'occurred_at', 'details',
    ],
    'charger_photos': [
      'id', 'charger_id', 'relative_path', 'source', 'created_at',
    ],
    'asset_counters': ['seq'],
    'local_operators': ['id', 'display_name', 'role', 'is_active', 'created_at'],
  };

  static final _photoArchiveName =
      RegExp(r'^photos/[0-9a-fA-F-]{36}\.(jpg|jpeg|png|webp|heic)$');
  static final _uuid = RegExp(r'^[0-9a-fA-F-]{36}$');

  Future<Directory> _photosRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'charger_photos'));
  }

  Future<Map<String, List<Map<String, Object?>>>> _snapshot() async {
    final db = await LocalDatabase.instance.database;
    return db.transaction((txn) async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in _columns.keys) {
        result[table] = await txn.query(table);
      }
      return result;
    });
  }

  /// Builds a ZIP in temporary app storage then saves it through Android's
  /// document picker. Returns false when the user cancels the save dialog.
  Future<bool> exportToLocalFile() async {
    final temp = await getTemporaryDirectory();
    final work = await Directory(
      p.join(temp.path, 'dcms_export_${const Uuid().v4()}'),
    ).create(recursive: true);
    final archivePath = p.join(work.path, 'DCMS-backup.zip');
    final archiveFile = File(archivePath);
    final manifestFile = File(p.join(work.path, 'manifest.json'));

    try {
      final tables = await _snapshot();
      final photosRoot = await _photosRoot();
      final files = <Map<String, Object?>>[];
      final fileSources = <String, File>{};
      for (final photo in tables['charger_photos']!) {
        final id = photo['id'] as String;
        final relativePath = photo['relative_path'] as String;
        if (!_uuid.hasMatch(id)) throw StateError('ID foto tidak valid');
        final original = p.normalize(p.join(photosRoot.path, relativePath));
        if (!p.isWithin(photosRoot.path, original)) {
          throw StateError('Lokasi file foto tidak aman');
        }
        final ext = p.extension(original).toLowerCase();
        final archiveName = 'photos/$id$ext';
        if (!_photoArchiveName.hasMatch(archiveName)) {
          throw StateError('Format foto tidak didukung: $archiveName');
        }
        final file = File(original);
        if (!await file.exists()) {
          throw StateError('Foto tidak ditemukan: $id. Backup dibatalkan.');
        }
        final size = await file.length();
        if (size > _maxPhotoBytes || size <= 0) {
          throw StateError('Ukuran foto tidak valid: $id');
        }
        final digest = sha256.convert(await file.readAsBytes()).toString();
        if (fileSources.containsKey(archiveName)) {
          throw StateError('Ada foto duplikat: $id');
        }
        files.add({
          'id': id,
          'archive_name': archiveName,
          'length': size,
          'sha256': digest,
        });
        fileSources[archiveName] = file;
      }
      final manifest = {
        'format': _format,
        'version': _formatVersion,
        'database_schema': 4,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'tables': tables,
        'files': files,
      };
      await manifestFile.writeAsString(jsonEncode(manifest), flush: true);

      final encoder = ZipFileEncoder();
      encoder.create(archivePath);
      try {
        await encoder.addFile(manifestFile, 'manifest.json');
        for (final entry in fileSources.entries) {
          await encoder.addFile(entry.value, entry.key);
        }
      } finally {
        await encoder.close();
      }
      if (await archiveFile.length() > _maxZipBytes) {
        throw StateError('Backup melebihi batas 512 MB.');
      }
      // Verify that the freshly generated ZIP can be read back, including
      // its manifest, foreign key references, and all photo checksums.
      await _readAndValidate(archivePath);

      final stamp = DateTime.now().toLocal().toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-');
      final saved = await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(
          sourceFilePath: archivePath,
          fileName: 'DCMS-backup-$stamp.zip',
          mimeTypesFilter: const ['application/zip'],
          localOnly: true,
        ),
      );
      return saved != null;
    } finally {
      if (await work.exists()) await work.delete(recursive: true);
    }
  }

  /// Opens the document picker and validates the archive before asking the
  /// user to consent to data replacement.
  Future<BackupPreview?> selectBackupForRestore() async {
    final filePath = await FlutterFileDialog.pickFile(
      params: const OpenFileDialogParams(
        dialogType: OpenFileDialogType.document,
        mimeTypesFilter: ['application/zip', 'application/octet-stream'],
        fileExtensionsFilter: ['zip'],
        localOnly: true,
        copyFileToCacheDir: true,
      ),
    );
    if (filePath == null) return null;
    return (await _readAndValidate(filePath)).preview;
  }

  /// Prepares restored photos under a new name so the old data is untouched
  /// until the database transaction commits. If validation or SQL fails,
  /// the new photo directory is removed and the old rows remain intact.
  Future<void> restore(BackupPreview preview) async {
    final batch = 'restored_${const Uuid().v4()}';
    final root = await _photosRoot();
    final staged = Directory(p.join(root.path, batch));
    var committed = false;
    try {
      final parsed = await _readAndValidate(
        preview.filePath,
        restoredPhotoBatch: batch,
      );
      final db = await LocalDatabase.instance.database;
      await db.transaction((txn) async {
        for (final table in [
          'charger_photos', 'charger_events', 'chargers',
          'owners', 'locations', 'asset_counters', 'local_operators', 
        ]) {
          await txn.delete(table);
        }
        for (final table in [
          'owners', 'locations', 'local_operators', 'chargers',
          'charger_events', 'charger_photos', 'asset_counters',
        ]) {
          for (final row in parsed.tables[table]!) {
            await txn.insert(table, row);
          }
        }
      }, exclusive: true);
      committed = true;
      // Previous photo files are intentionally not deleted here. Cleanup and
      // storage reclamation will be added after recovery testing.
    } finally {
      if (!committed && await staged.exists()) {
        await staged.delete(recursive: true);
      }
    }
  }

  Future<_ParsedBackup> _readAndValidate(
    String filePath, {
    String? restoredPhotoBatch,
  }) async {
    final inputFile = File(filePath);
    if (!await inputFile.exists()) throw StateError('File backup tidak ditemukan.');
    if (await inputFile.length() > _maxZipBytes) {
      throw StateError('File backup lebih dari 512 MB.');
    }
    final stream = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(stream, verify: true);
      final entries = <String, ArchiveFile>{};
      for (final entry in archive) {
        if (!entry.isFile || entry.isSymbolicLink) {
          throw const FormatException('Arsip berisi entri yang tidak diizinkan');
        }
        final name = entry.name;
        if (name != 'manifest.json' && !_photoArchiveName.hasMatch(name)) {
          throw FormatException('Nama entri arsip tidak valid: $name');
        }
        if (entries.containsKey(name)) {
          throw const FormatException('Arsip memiliki file duplikat');
        }
        if ((name == 'manifest.json' && entry.size > _maxManifestBytes) ||
            (name != 'manifest.json' && entry.size > _maxPhotoBytes)) {
          throw const FormatException('Ukuran entri arsip melampaui batas');
        }
        entries[name] = entry;
      }
      final manifestEntry = entries['manifest.json'];
      if (manifestEntry == null) throw const FormatException('Manifest tidak ditemukan');
      final manifestBytes = manifestEntry.readBytes();
      if (manifestBytes == null) throw const FormatException('Manifest tidak dapat dibaca');
      final parsed = jsonDecode(utf8.decode(manifestBytes));
      if (parsed is! Map<String, dynamic> || parsed['format'] != _format) {
        throw const FormatException('File bukan backup DCMS');
      }
      final legacy = parsed['version'] == 1 && parsed['database_schema'] == 3;
      final current = parsed['version'] == _formatVersion &&
          parsed['database_schema'] == 4;
      if (!legacy && !current) {
        throw const FormatException('Versi backup DCMS tidak didukung');
      }
      final createdAt = parsed['created_at'];
      if (createdAt is! String || DateTime.tryParse(createdAt) == null) {
        throw const FormatException('Tanggal backup tidak valid');
      }

      final rawTables = parsed['tables'];
      if (rawTables is! Map<String, dynamic> ||
          rawTables.length != _columns.length - (legacy ? 1 : 0)) {
        throw const FormatException('Daftar tabel backup tidak valid');
      }
      final tables = <String, List<Map<String, Object?>>>{};
      for (final table in _columns.keys) {
        if (legacy && table == 'local_operators') {
          tables[table] = [];
          continue;
        }
        final rawRows = rawTables[table];
        if (rawRows is! List || rawRows.length > 20000) {
          throw FormatException('Jumlah data tabel $table tidak valid');
        }
        final rows = <Map<String, Object?>>[];
        final accepted = _columns[table]!.toSet();
        for (final row in rawRows) {
          if (row is! Map) throw FormatException('Baris $table tidak valid');
          final normalized = <String, Object?>{};
          for (final field in row.entries) {
            if (field.key is! String || !accepted.contains(field.key) ||
                (field.value != null &&
                 field.value is! String &&
                 field.value is! num)) {
              throw FormatException('Kolom tabel $table tidak valid');
            }
            normalized[field.key as String] = field.value as Object?;
          }
          if (!normalized.containsKey(table == 'asset_counters' ? 'seq' : 'id')) {
            throw FormatException('Primary key $table tidak ada');
          }
          rows.add(normalized);
        }
        tables[table] = rows;
      }

      final validIds = <String, Set<String>>{};
      for (final table in [
        'owners', 'locations', 'chargers', 'charger_events',
        'charger_photos', 'local_operators',
      ]) {
        final ids = <String>{};
        for (final row in tables[table]!) {
          final id = row['id'];
          if (id is! String || !_uuid.hasMatch(id) || !ids.add(id)) {
            throw FormatException('ID data $table tidak valid atau duplikat');
          }
        }
        validIds[table] = ids;
      }

      for (final charger in tables['chargers']!) {
        if (charger['asset_code'] is! String ||
            charger['brand'] is! String ||
            (charger['owner_id'] != null &&
                !validIds['owners']!.contains(charger['owner_id'])) ||
            (charger['location_id'] != null &&
                !validIds['locations']!.contains(charger['location_id']))) {
          throw const FormatException('Data charger/pemilik/lokasi tidak sesuai');
        }
      }
      for (final operator in tables['local_operators']!) {
        if (operator['display_name'] is! String ||
            !['technician', 'supervisor', 'admin'].contains(operator['role']) ||
            ![0, 1].contains(operator['is_active']) ||
            operator['created_at'] is! String) {
          throw const FormatException('Data operator tidak valid');
        }
      }
      for (final table in ['charger_events', 'charger_photos']) {
        for (final row in tables[table]!) {
          if (!validIds['chargers']!.contains(row['charger_id'])) {
            throw FormatException('Referensi charger tidak valid: $table');
          }
          if (table == 'charger_events' &&
              row['operator_id'] != null &&
              !validIds['local_operators']!.contains(row['operator_id'])) {
            throw const FormatException('Referensi operator audit tidak valid');
          }
        }
      }
      for (final counter in tables['asset_counters']!) {
        if (counter['seq'] is! int || (counter['seq'] as int) < 1) {
          throw const FormatException('Nomor urut aset tidak valid');
        }
      }

      final photoRows = tables['charger_photos']!;
      final rawFiles = parsed['files'];
      if (rawFiles is! List || rawFiles.length != photoRows.length ||
          rawFiles.length != entries.length - 1) {
        throw const FormatException('Jumlah file foto tidak cocok');
      }

      final photosById = <String, Map<String, Object?>>{};
      for (final row in photoRows) {
        final id = row['id'];
        if (id is! String || !_uuid.hasMatch(id) ||
            photosById.containsKey(id)) {
          throw const FormatException('ID foto tidak valid/duplikat');
        }
        photosById[id] = row;
      }

      final restoredRoot = restoredPhotoBatch == null
          ? null
          : Directory(p.join((await _photosRoot()).path, restoredPhotoBatch));
      final processedNames = <String>{};
      for (final raw in rawFiles) {
        if (raw is! Map) throw const FormatException('Metadata foto tidak valid');
        final id = raw['id'];
        final archiveName = raw['archive_name'];
        final length = raw['length'];
        final digest = raw['sha256'];
        if (id is! String || archiveName is! String ||
            length is! int || digest is! String ||
            length <= 0 || length > _maxPhotoBytes ||
            !photosById.containsKey(id) ||
            !_photoArchiveName.hasMatch(archiveName) ||
            archiveName != 'photos/$id${p.extension(archiveName)}' ||
            !processedNames.add(archiveName)) {
          throw const FormatException('Metadata arsip foto tidak valid');
        }
        final entry = entries[archiveName];
        if (entry == null || entry.size != length) {
          throw FormatException('Foto hilang/tidak cocok: $id');
        }
        final bytes = entry.readBytes();
        if (bytes == null || bytes.length != length ||
            sha256.convert(bytes).toString() != digest) {
          throw FormatException('Checksum foto tidak cocok: $id');
        }
        if (restoredRoot != null) {
          final relative = p.join(
            restoredPhotoBatch!, '$id${p.extension(archiveName)}',
          );
          final target = File(p.join((await _photosRoot()).path, relative));
          await target.parent.create(recursive: true);
          await target.writeAsBytes(bytes, flush: true);
          photosById[id]!['relative_path'] = relative;
        }
      }

      return _ParsedBackup(
        tables: tables,
        preview: BackupPreview(
          filePath: filePath,
          createdAt: createdAt,
          chargers: tables['chargers']!.length,
          photos: photoRows.length,
          owners: tables['owners']!.length,
          locations: tables['locations']!.length,
          operators: tables['local_operators']!.length,
        ),
      );
    } finally {
      stream.closeSync();
    }
  }
}
