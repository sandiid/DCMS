import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/workflow_outbox.dart';
import '../data/workshop_workflow_repository.dart';

/// Manual retry/review panel. Never silently drops unconfirmed transfers,
/// stock receipts or procurement operations after process restart.
class PendingWorkflowsScreen extends StatefulWidget {
  const PendingWorkflowsScreen({super.key});

  @override
  State<PendingWorkflowsScreen> createState() => _PendingWorkflowsScreenState();
}

class _PendingWorkflowsScreenState extends State<PendingWorkflowsScreen> {
  static const repository = WorkshopWorkflowRepository();
  late Future<List<PendingWorkflowCommand>> pending;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    pending = repository.pendingOperations();
  }

  void refresh() {
    if (!mounted) return;
    final nextPending = repository.pendingOperations();
    setState(() {
      pending = nextPending;
    });
  }

  Future<void> replay(PendingWorkflowCommand command) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await repository.retryPending(command);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Operasi dikonfirmasi Supabase.')),
      );
      refresh();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> replayAll(List<PendingWorkflowCommand> commands) async {
    if (busy || commands.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      for (final command in commands) {
        await repository.retryPending(command);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Semua operasi diterima server.')),
      );
      refresh();
    } catch (e) {
      if (mounted) setState(() => error =
          'Sinkronisasi berhenti: $e. Operasi yang belum dikonfirmasi '
          'tetap disimpan. Periksa status dan coba ulang.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cancel(PendingWorkflowCommand command) async {
    if (busy) return;
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan perintah lokal?'),
        content: const Text(
          'Perintah ini mungkin telah diproses server, hanya responsnya '
          'yang hilang. Membuang antrean lalu mengulangi dari formulir '
          'dengan ID berbeda berisiko menggandakan transfer/penerimaan. '
          'Periksa stok dan riwayat cloud terlebih dahulu.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Pertahankan')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus dari antrean')),
        ],
      ),
    );
    if (!mounted || allow != true) return;
    setState(() => busy = true);
    try {
      await repository.cancelPending(command);
      if (mounted) refresh();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Antrean Operasi Cloud'),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.go('/'),
      ),
      actions: [
        IconButton(
          tooltip: 'Muat ulang antrean',
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Card(child: Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'Perintah inspeksi, perbaikan, stok, transfer dan pengadaan '
            'disimpan sementara pada SQLite terpisah sebelum dikirim. '
            'Status tertunda BUKAN bukti server berhasil. '
            'Data lama dcms.db tidak disentuh dan sinkronisasi ini '
            'belum mencakup seluruh fitur charger/foto/import.',
          ),
        )),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(
          error!, style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        FutureBuilder<List<PendingWorkflowCommand>>(
          future: pending,
          builder: (ctx, snapshot) {
            if (!snapshot.hasData) {
              if (snapshot.hasError) return Text(
                'Tidak dapat membaca antrean: ${snapshot.error}',
              );
              return const Center(child: CircularProgressIndicator());
            }
            final commands = snapshot.data!;
            if (commands.isEmpty) return const Padding(
              padding: EdgeInsets.all(14),
              child: Text('Tidak ada operasi workflow tertunda untuk akun ini.'),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${commands.length} operasi belum dikonfirmasi',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: busy ? null : () => replayAll(commands),
                  icon: const Icon(Icons.sync),
                  label: const Text('Kirim Ulang Semua'),
                ),
                const SizedBox(height: 10),
                for (final command in commands)
                  Card(child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(command.action, style:
                            Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 4),
                        Text(command.createdAt),
                        SelectableText('Operation ID: ${command.id}'),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, children: [
                          OutlinedButton(
                            onPressed: busy ? null : () => replay(command),
                            child: const Text('Coba Ulang'),
                          ),
                          TextButton(
                            onPressed: busy ? null : () => cancel(command),
                            child: const Text('Batalkan'),
                          ),
                        ]),
                      ],
                    ),
                  )),
              ],
            );
          },
        ),
      ],
    ),
  );
}
