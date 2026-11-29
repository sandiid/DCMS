import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../chargers/presentation/charger_detail_screen.dart';
import '../../chargers/presentation/charger_list_screen.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import '../../operators/data/operator_repository.dart';
import 'package:dcms/features/backup/data/dcms_backup_service.dart';
import '../../../core/cloud/cloud_runtime.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool busy = false;
  String? operation;

  void message(String content) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(content)));
  }

  Future<void> export() async {
    setState(() {
      busy = true;
      operation = 'Membuat backup...';
    });
    try {
      final success = await ref.read(backupServiceProvider).exportToLocalFile();
      if (success) {
        message('Backup tersimpan. Simpan salinan di lokasi lokal yang aman.');
      } else {
        message('Penyimpanan backup dibatalkan.');
      }
    } catch (error) {
      message('Backup gagal: $error');
    } finally {
      if (mounted) setState(() {
        busy = false;
        operation = null;
      });
    }
  }

  Future<bool> confirmRestore(BackupPreview preview) async {
    var confirmation = '';
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Ganti semua data lokal?'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Restore akan MENGGANTI seluruh data charger, pemilik, '
                      'lokasi, riwayat, dan foto di SQLite perangkat ini saja. '
                      'Database Supabase tidak diubah oleh restore ZIP lokal.',
                    ),
                    const SizedBox(height: 12),
                    Text('Backup dibuat: ${preview.createdAt}'),
                    Text('Charger: ${preview.chargers}'),
                    Text('Foto: ${preview.photos}'),
                    Text('Pemilik: ${preview.owners}'),
                    Text('Lokasi: ${preview.locations}'),
                    Text('Operator: ${preview.operators}'),
                    const SizedBox(height: 12),
                    const Text(
                      'Sebaiknya buat backup data saat ini terlebih dahulu. '
                      'Tindakan ini tidak dapat dibatalkan lewat aplikasi.',
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Ketik PULIHKAN untuk konfirmasi',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) =>
                          setDialogState(() => confirmation = value),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: confirmation == 'PULIHKAN'
                      ? () => Navigator.pop(dialogContext, true)
                      : null,
                  child: const Text('Ganti dan Pulihkan'),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> restore() async {
    setState(() {
      busy = true;
      operation = 'Memeriksa arsip...';
    });
    try {
      final service = ref.read(backupServiceProvider);
      final selected = await service.selectBackupForRestore();
      if (selected == null || !mounted) return;
      setState(() => operation = null);
      if (!await confirmRestore(selected)) return;
      if (!mounted) return;
      setState(() => operation = 'Memulihkan data dan foto...');
      await service.restore(selected);
      ref.invalidate(chargerCountProvider);
      ref.invalidate(chargerListProvider);
      ref.invalidate(chargerDetailProvider);
      ref.invalidate(chargerPhotosProvider);
      ref.invalidate(operatorsProvider);
      ref.read(activeOperatorIdProvider.notifier).state = null;
      if (!mounted) return;
      message('Restore SQLite lama selesai. Data Supabase tidak berubah.');
      context.go('/');
    } catch (error) {
      message('Restore gagal, periksa arsip: $error');
    } finally {
      if (mounted) setState(() {
        busy = false;
        operation = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Backup & Restore'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: busy ? null : () => context.go('/'),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(CloudRuntime.shouldUseCloud ? 'Arsip SQLite Lama' : 'Backup Lokal',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'Backup ini hanya mencadangkan arsip SQLite lama pada HP ini, '
              'bukan database PostgreSQL atau Storage Supabase. '
              'Untuk backup cloud diperlukan proses backup server tersendiri.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: busy ? null : export,
              icon: const Icon(Icons.save_alt),
              label: const Text('Buat & Simpan Backup'),
            ),
            const SizedBox(height: 24),
            Text('Pulihkan Data', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Pilih arsip backup DCMS. Aplikasi akan memeriksa data, file '
              'foto, dan checksum sebelum melakukan penggantian.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : restore,
              icon: const Icon(Icons.restore),
              label: const Text('Pilih Backup untuk Restore'),
            ),
            if (busy) ...[
              const SizedBox(height: 24),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 8),
              Center(child: Text(operation ?? 'Menunggu konfirmasi...')),
            ],
            const SizedBox(height: 24),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Penting: Arsip ZIP tidak dienkripsi. Hindari perangkat '
                  'bersama dan layanan penyimpanan online. Simpan salinan '
                  'di media lokal yang aman. Backup/restore masih perlu '
                  'lulus pengujian di HP sebelum dipakai untuk data perusahaan.',
                ),
              ),
            ),
          ],
        ),
      );
}
