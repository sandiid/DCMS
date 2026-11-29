import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cloud/cloud_runtime.dart';
import '../../backup/data/dcms_backup_service.dart';
import '../../chargers/presentation/charger_list_screen.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import '../data/legacy_migration_service.dart';

/// Dedicated cutover tool. Local SQLite remains intact after success.
class LegacyMigrationScreen extends ConsumerStatefulWidget {
  const LegacyMigrationScreen({super.key});

  @override
  ConsumerState<LegacyMigrationScreen> createState() =>
      _LegacyMigrationScreenState();
}

class _LegacyMigrationScreenState extends ConsumerState<LegacyMigrationScreen> {
  final migration = const LegacyMigrationService();
  Map<String, int>? localCounts;
  String? cloudStatus;
  String? errorMessage;
  bool busy = false;
  bool backupSaved = false;
  bool acknowledge = false;
  int sentPhotos = 0;
  int totalPhotos = 0;
  LegacyMigrationResult? completed;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      errorMessage = null;
    });
    try {
      final counts = await migration.counts();
      final status = CloudRuntime.isReady
          ? await migration.currentCloudStatus()
          : null;
      if (!mounted) return;
      setState(() {
        localCounts = counts;
        cloudStatus = status;
        totalPhotos = counts['photos'] ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() => errorMessage = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> saveBackup() async {
    setState(() {
      busy = true;
      errorMessage = null;
    });
    try {
      final exported = await DcmsBackupService().exportToLocalFile();
      if (!mounted) return;
      if (exported) {
        setState(() => backupSaved = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup SQLite ZIP berhasil disimpan.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => errorMessage = 'Backup gagal: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> runMigration() async {
    if (busy || !backupSaved || !acknowledge) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Mulai migrasi ke Supabase?'),
        content: const Text(
          'Data pemilik, lokasi, charger, UUID/QR, audit dan foto akan '
          'diunggah ke organisasi DCMS Workshop. '
          'Database SQLite dan ZIP backup tidak dihapus. '
          'Jika upload terputus, buka halaman ini dan coba lagi dengan '
          'snapshot yang sama. Jangan registrasi charger baru sampai '
          'verifikasi selesai.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Migrasikan data')),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      busy = true;
      errorMessage = null;
      sentPhotos = 0;
    });
    try {
      final result = await migration.migrate(
        onPhotoProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            sentPhotos = done;
            totalPhotos = total;
          });
        },
      );
      if (!mounted) return;
      ref.invalidate(chargerListProvider);
      ref.invalidate(chargerCountProvider);
      setState(() {
        cloudStatus = 'complete';
        completed = result;
      });
    } catch (error) {
      if (mounted) setState(() {
        errorMessage = 'Migrasi belum selesai: $error. '
          'Data lokal tetap ada. Jangan menghapus database/backup dan '
          'gunakan tombol migrasi lagi setelah masalah diperbaiki.';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = CloudRuntime.isReady;
    final counts = localCounts;
    final alreadyComplete = cloudStatus == 'complete';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Migrasi SQLite ke Supabase'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
        actions: [
          IconButton(
            tooltip: 'Periksa kembali',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Proses satu kali untuk memindahkan data SQLite dari HP ini '
                'ke DCMS Workshop. UUID dan kode QR dipertahankan. '
                'Backup ZIP wajib disimpan sebelum memulai. '
                'Jangan uninstall DCMS atau hapus data aplikasi selama migrasi.',
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (!configured) const Text(
            'Supabase belum aktif. Jalankan Flutter dengan konfigurasi cloud.'
          ),
          if (counts != null) ...[
            Text('Data lokal ditemukan:',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final item in {
              'Charger': counts['chargers'] ?? 0,
              'Pemilik': counts['owners'] ?? 0,
              'Lokasi': counts['locations'] ?? 0,
              'Audit': counts['events'] ?? 0,
              'Foto': counts['photos'] ?? 0,
              'Profil operator lama': counts['operators'] ?? 0,
            }.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${item.key}: ${item.value}'),
              ),
          ],
          const SizedBox(height: 12),
          Text('Status migrasi cloud: ${cloudStatus ?? 'belum dimulai'}'),
          const SizedBox(height: 12),
          if (alreadyComplete) ...[
            const Text(
              'Migrasi telah dinyatakan lengkap oleh server. '
              'Data SQLite lama tetap disimpan sebagai arsip.',
              style: TextStyle(color: Colors.greenAccent),
            ),
            if (completed != null)
              Text('Verifikasi: ${completed!.counts}'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.go('/chargers'),
              child: const Text('Buka Inventaris Supabase'),
            ),
          ] else ...[
            FilledButton.icon(
              onPressed: busy ? null : saveBackup,
              icon: const Icon(Icons.save_alt),
              label: Text(backupSaved
                  ? 'Backup ZIP tersimpan — simpan ulang'
                  : '1. Simpan Backup ZIP SQLite'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: acknowledge,
              onChanged: busy ? null :
                  (value) => setState(() => acknowledge = value ?? false),
              title: const Text('2. Saya telah menyimpan ZIP dan memastikan '
                  'koneksi internet tersedia'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: busy || !configured || !backupSaved || !acknowledge
                  || counts == null ? null : runMigration,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const Text('3. Migrasikan dan verifikasi'),
            ),
            if (totalPhotos > 0)
              Text('Foto cloud yang diproses: $sentPhotos/$totalPhotos'),
          ],
          if (errorMessage != null) ...[
            const SizedBox(height: 12),
            Text(errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
