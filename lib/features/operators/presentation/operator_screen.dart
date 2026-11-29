import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/operator_repository.dart';

class OperatorScreen extends ConsumerStatefulWidget {
  const OperatorScreen({super.key});

  @override
  ConsumerState<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends ConsumerState<OperatorScreen> {
  bool saving = false;

  Future<void> createOperator() async {
    var name = '';
    var role = 'technician';
    final key = GlobalKey<FormState>();
    final data = await showDialog<({String name, String role})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: const Text('Tambah Operator Lokal'),
          content: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  autofocus: true,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Nama operator'),
                  onChanged: (value) => name = value,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Nama wajib diisi'
                      : null,
                ),
                DropdownButtonFormField<String>(
                  value: role,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Role (informasi)'),
                  items: const [
                    DropdownMenuItem(value: 'technician', child: Text('Teknisi')),
                    DropdownMenuItem(value: 'supervisor', child: Text('Supervisor')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: (value) {
                    if (value != null) updateDialog(() => role = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) {
                  Navigator.pop(dialogContext, (name: name.trim(), role: role));
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (data == null || !mounted) return;
    setState(() => saving = true);
    try {
      final created = await ref.read(operatorRepositoryProvider).create(
            name: data.name,
            role: data.role,
          );
      ref.read(activeOperatorIdProvider.notifier).state = created.id;
      ref.invalidate(operatorsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Operator ${created.name} dipilih untuk sesi ini')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuat operator: $error')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final operators = ref.watch(operatorsProvider);
    final selectedId = ref.watch(activeOperatorIdProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Operator Lokal'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Pilih operator yang sedang menggunakan perangkat. '
              'Pilihan hanya berlaku sampai aplikasi dimulai ulang. '
              'Belum ada login/PIN; identitas dan role belum dapat '
              'digunakan sebagai kontrol keamanan.',
            ),
          ),
          Expanded(
            child: operators.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => Center(
                child: Text('Gagal memuat operator: $error'),
              ),
              data: (items) => items.isEmpty
                  ? const Center(child: Text('Belum ada operator. Tambahkan operator pertama.'))
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final operator = items[index];
                        return RadioListTile<String>(
                          title: Text(operator.name),
                          subtitle: Text(operator.roleLabel),
                          value: operator.id,
                          groupValue: selectedId,
                          onChanged: operator.active && !saving
                              ? (id) {
                                  ref.read(activeOperatorIdProvider.notifier).state = id;
                                  context.go('/');
                                }
                              : null,
                        );
                      },
                    ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: saving ? null : createOperator,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: Text(saving ? 'Menyimpan...' : 'Tambah Operator'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
