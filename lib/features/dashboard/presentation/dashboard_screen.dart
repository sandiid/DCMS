import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../chargers/data/charger_repository.dart';
import '../../operators/data/operator_repository.dart';

final chargerCountProvider = FutureProvider<int>(
  (ref) => ref.read(chargerRepositoryProvider).count(),
);

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Operator aktif', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    selected == null
                        ? 'Belum dipilih — pilih operator sebelum menambah atau mengubah data'
                        : '${selected.name} (${selected.roleLabel})',
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/operators'),
                    icon: const Icon(Icons.badge_outlined),
                    label: const Text('Pilih / Tambah Operator'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => context.go('/chargers'),
            icon: const Icon(Icons.battery_charging_full),
            label: const Text('Buka Charger Inventory'),
          ),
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
            label: const Text('Backup & Restore Lokal'),
          ),
          const SizedBox(height: 12),
          const Text('Inventaris aktif masih tersimpan di SQLite. Login cloud belum menyinkronkan data.'),
        ],
      ),
    );
  }
}
