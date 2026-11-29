import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../chargers/data/charger_repository.dart';
import '../../operators/data/operator_repository.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/legacy_migration_service.dart';

final chargerCountProvider = FutureProvider<int>(
  (ref) => ref.read(chargerRepositoryProvider).count(),
);

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloudMode = CloudRuntime.shouldUseCloud;
    final cloudUser = CloudRuntime.client?.auth.currentUser;
    final count = ref.watch(chargerCountProvider);
    final operators = ref.watch(operatorsProvider);
    final selectedId = ref.watch(activeOperatorIdProvider);
    final current = operators.valueOrNull
        ?.where((operator) => operator.id == selectedId)
        .toList();
    final selected = current == null || current.isEmpty ? null : current.first;
    return Scaffold(
      appBar: AppBar(title: const Text('DCMS / Workshop')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Dashboard', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total charger terdaftar'),
                  const SizedBox(height: 8),
                  count.when(
                    data: (value) => Text('$value', style: const TextStyle(fontSize: 36)),
                    loading: () => const CircularProgressIndicator(),
                    error: (error, stack) => Text('Gagal memuat: $error'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!cloudMode) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Operator lokal (legacy)',
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(selected?.name ?? 'Belum memilih operator lokal'),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/operators'),
                      icon: const Icon(Icons.badge_outlined),
                      label: const Text('Kelola operator lokal'),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Supabase — DCMS Workshop',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(cloudUser?.email ?? 'Belum login — masuk ke Cloud'),
                    const SizedBox(height: 8),
                    const Text(
                      'Inventaris utama dibaca dari PostgreSQL. '
                      'Jika data SQLite lama belum muncul, lakukan migrasi '
                      'sebelum membuat aset baru di cloud.',
                    ),
                    const SizedBox(height: 8),
                    FutureBuilder<String?>(
                      future: cloudUser == null ? null :
                          const LegacyMigrationService().currentCloudStatus(),
                      builder: (context, status) => Text(
                        'Migrasi SQLite: ${cloudUser == null ? 'perlu login' : status.hasError
                          ? 'tidak dapat dicek' : status.data ?? 'belum dilakukan'}',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/legacy/migrate'),
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: const Text('Migrasikan Database Lokal Lama'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/legacy/inventory'),
                      icon: const Icon(Icons.inventory_2_outlined),
                      label: const Text('Lihat Arsip SQLite Lama'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => context.go('/chargers'),
            icon: const Icon(Icons.battery_charging_full),
            label: const Text('Buka Charger Inventory'),
          ),
          if (cloudMode) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.go('/workshop/parts'),
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Komponen, Stok & Pengadaan'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => context.go('/workshop/pending'),
              icon: const Icon(Icons.sync_problem_outlined),
              label: const Text('Periksa Antrean Operasi Cloud'),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => context.go('/cloud'),
            icon: const Icon(Icons.cloud_outlined),
            label: const Text('Supabase Cloud / Login'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => context.go('/backup'),
            icon: const Icon(Icons.backup_outlined),
            label: Text(cloudMode ? 'Arsip Backup SQLite (bukan backup cloud)' : 'Backup & Restore Lokal'),
          ),
          const SizedBox(height: 12),
          Text(cloudMode
              ? 'Mode Supabase aktif ketika sudah login. Koneksi internet diperlukan; '
                'offline sync belum tersedia. Database SQLite lama tetap disimpan.'
              : 'Mode SQLite legacy: konfigurasi cloud belum aktif pada build ini.'),
        ],
      ),
    );
  }
}
