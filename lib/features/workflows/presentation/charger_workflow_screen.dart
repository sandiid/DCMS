import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/cloud/cloud_runtime.dart';
import '../data/workshop_workflow_repository.dart';

/// Charger-specific workflow. Every mutation is checked by the server;
/// a PASS inspection never automatically sets READY_FOR_USE.
class ChargerWorkflowScreen extends StatefulWidget {
  const ChargerWorkflowScreen({super.key, required this.chargerId});
  final String chargerId;

  @override
  State<ChargerWorkflowScreen> createState() => _ChargerWorkflowScreenState();
}

class _ChargerWorkflowScreenState extends State<ChargerWorkflowScreen> {
  static const repo = WorkshopWorkflowRepository();
  late Future<Map<String, dynamic>> overview;
  WorkflowOperation? pending;
  bool busy = false;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    overview = repo.chargerOverview(widget.chargerId);
  }

  void refresh() {
    if (!mounted) return;
    final nextOverview = repo.chargerOverview(widget.chargerId);
    setState(() {
      overview = nextOverview;
    });
  }

  void warn(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> execute(String action, Map<String, dynamic> fields) async {
    if (busy) return;
    if (pending != null) {
      warn('Ada operasi belum dikonfirmasi. Coba ulang dahulu.');
      return;
    }
    pending = WorkflowOperation(action: action, fields: fields);
    await retry();
  }

  Future<void> retry() async {
    final operation = pending;
    if (operation == null || busy) return;
    setState(() {
      busy = true;
      errorMessage = null;
    });
    try {
      await repo.execute(operation);
      pending = null;
      if (!mounted) return;
      warn('Perubahan tersimpan di Supabase.');
      refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() => errorMessage =
          'Belum terkonfirmasi: $error. '
          'Coba ulang dengan operation ID yang sama. '
          'Jangan membuat operasi baru jika respons sebelumnya belum pasti.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> discardPending() async {
    final agree = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan operasi tertunda?'),
        content: const Text(
          'Server mungkin sudah menerima permintaan pertama. '
          'Membuang operation ID dan mengirim ulang sebagai operasi baru '
          'bisa membuat data ganda. Periksa kondisi cloud dahulu.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tetap retry')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Batalkan')),
        ],
      ),
    );
    if (!mounted || agree != true) return;
    setState(() {
      pending = null;
      errorMessage = null;
    });
    refresh();
  }

  Future<void> recordInspection() async {
    var result = 'incomplete';
    var battery = '';
    var procedure = '';
    var minutes = '';
    var voltage = '';
    var current = '';
    var notes = '';
    var compatible = false;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, change) => AlertDialog(
          title: const Text('Catat Pengujian Charger'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('PASS berarti charger mengisi baterai sesuai SOP. '
                    'PASS bukan persetujuan Ready for Use.'),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: result,
                  decoration: const InputDecoration(labelText: 'Hasil'),
                  items: const [
                    DropdownMenuItem(value: 'incomplete', child: Text('Belum selesai')),
                    DropdownMenuItem(value: 'fail', child: Text('FAIL')),
                    DropdownMenuItem(value: 'pass', child: Text('PASS')),
                  ],
                  onChanged: (v) => change(() => result = v ?? 'incomplete'),
                ),
                TextField(onChanged: (v) => battery = v,
                    decoration: const InputDecoration(labelText: 'Tipe baterai yang diuji')),
                TextField(onChanged: (v) => procedure = v,
                    decoration: const InputDecoration(labelText: 'Referensi SOP pengujian')),
                TextField(onChanged: (v) => minutes = v,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Durasi (menit)')),
                TextField(onChanged: (v) => voltage = v,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Tegangan hasil tes (V)')),
                TextField(onChanged: (v) => current = v,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Arus hasil tes (A)')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: compatible,
                  title: const Text('Kecocokan baterai dan charger sudah diverifikasi'),
                  onChanged: (v) => change(() => compatible = v ?? false),
                ),
                TextField(onChanged: (v) => notes = v, maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Catatan inspeksi')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                final duration = int.tryParse(minutes);
                final v = voltage.trim().isEmpty
                    ? null : double.tryParse(voltage.replaceAll(',', '.'));
                final a = current.trim().isEmpty
                    ? null : double.tryParse(current.replaceAll(',', '.'));
                if (result == 'pass' &&
                    (!compatible || procedure.trim().length < 3 ||
                      duration == null || duration < 1)) {
                  warn('PASS memerlukan SOP, durasi dan verifikasi kompatibilitas.');
                  return;
                }
                if ((voltage.trim().isNotEmpty && (v == null || v <= 0 || !v.isFinite)) ||
                    (current.trim().isNotEmpty && (a == null || a <= 0 || !a.isFinite))) {
                  warn('Tegangan dan arus harus berupa angka positif.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'charger_id': widget.chargerId,
                  'result': result,
                  'battery_type': battery.trim(),
                  'compatibility_confirmed': compatible,
                  'procedure_reference': procedure.trim(),
                  'duration_minutes': duration,
                  'measured_voltage': v,
                  'measured_current': a,
                  'notes': notes.trim(),
                });
              },
              child: const Text('Catat'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || payload == null) return;
    await execute('inspect', payload);
  }

  Future<void> reviewReadiness() async {
    var status = 'hold';
    var notes = '';
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Persetujuan Kesiapan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Hanya Supervisor/Admin dapat menyatakan Ready. '
                  'Harus ada PASS terbaru, tanpa perbaikan/kekurangan aktif.'),
              DropdownButtonFormField<String>(
                value: status,
                items: const [
                  DropdownMenuItem(value: 'hold', child: Text('Tahan / Hold')),
                  DropdownMenuItem(value: 'not_ready', child: Text('Belum siap')),
                  DropdownMenuItem(value: 'ready_for_use', child: Text('Ready for Use')),
                ],
                onChanged: (v) => change(() => status = v ?? 'hold'),
              ),
              TextField(
                onChanged: (v) => notes = v,
                decoration: const InputDecoration(labelText: 'Alasan / persetujuan'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                if (status == 'ready_for_use' && notes.trim().length < 3) {
                  warn('Isi alasan pelepasan charger.');
                  return;
                }
                Navigator.pop(ctx, {
                  'charger_id': widget.chargerId,
                  'status': status,
                  'notes': notes.trim(),
                });
              },
              child: const Text('Simpan keputusan'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || payload == null) return;
    await execute('set_readiness', payload);
  }

  Future<void> openRepair() async {
    var title = '';
    var priority = 'normal';
    var notes = '';
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Buka Pekerjaan Perbaikan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(onChanged: (v) => title = v,
                  decoration: const InputDecoration(labelText: 'Judul kerusakan *')),
              DropdownButtonFormField<String>(
                value: priority,
                decoration: const InputDecoration(labelText: 'Prioritas'),
                items: const [
                  DropdownMenuItem(value: 'low', child: Text('Rendah')),
                  DropdownMenuItem(value: 'normal', child: Text('Normal')),
                  DropdownMenuItem(value: 'high', child: Text('Tinggi')),
                  DropdownMenuItem(value: 'critical', child: Text('Kritis')),
                ],
                onChanged: (v) => change(() => priority = v ?? 'normal'),
              ),
              TextField(onChanged: (v) => notes = v, maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Diagnosis awal')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                if (title.trim().length < 3) return;
                Navigator.pop(ctx, {
                  'charger_id': widget.chargerId,
                  'title': title.trim(),
                  'priority': priority,
                  'notes': notes.trim(),
                });
              },
              child: const Text('Buka perbaikan'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || payload == null) return;
    await execute('repair_open', payload);
  }

  Future<void> changeRepair(Map<String, dynamic> repair) async {
    var status = 'in_progress';
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Ubah Status Perbaikan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(repair['title']?.toString() ?? 'Perbaikan'),
              DropdownButtonFormField<String>(
                value: status,
                items: const [
                  DropdownMenuItem(value: 'diagnosing', child: Text('Diagnosis')),
                  DropdownMenuItem(value: 'in_progress', child: Text('Dikerjakan')),
                  DropdownMenuItem(value: 'waiting_parts', child: Text('Menunggu komponen')),
                  DropdownMenuItem(value: 'completed', child: Text('Selesai')),
                  DropdownMenuItem(value: 'cancelled', child: Text('Dibatalkan')),
                ],
                onChanged: (v) => change(() => status = v ?? 'in_progress'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, status),
                child: const Text('Konfirmasi')),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    await execute('repair_status', {
      'repair_id': repair['id'],
      'status': selected,
    });
  }

  Future<void> reportShortage() async {
    var name = '';
    var quantity = '';
    var notes = '';
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lapor Kekurangan Komponen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(onChanged: (v) => name = v,
                decoration: const InputDecoration(labelText: 'Nama/part komponen')),
            TextField(onChanged: (v) => quantity = v,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah kurang')),
            TextField(onChanged: (v) => notes = v,
                decoration: const InputDecoration(labelText: 'Catatan')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final count = int.tryParse(quantity);
              if (name.trim().length < 2 || count == null || count < 1) return;
              Navigator.pop(ctx, {
                'charger_id': widget.chargerId,
                'requested_name': name.trim(),
                'required_quantity': count,
                'notes': notes.trim(),
              });
            },
            child: const Text('Laporkan'),
          ),
        ],
      ),
    );
    if (!mounted || payload == null) return;
    await execute('shortage_report', payload);
  }

  Future<void> updateShortage(Map<String, dynamic> item) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Ubah Status Kekurangan'),
        children: [
          for (final status in ['ordered','resolved','cancelled'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, status),
              child: Text(switch(status) {
                'ordered' => 'Sedang dipesan',
                'resolved' => 'Sudah terpenuhi',
                _ => 'Dibatalkan',
              }),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    await execute('shortage_resolve', {
      'shortage_id': item['id'],
      'status': selected,
    });
  }

  Widget sectionTitle(String title) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Inspeksi & Perbaikan'),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.go('/chargers/${widget.chargerId}'),
      ),
      actions: [
        IconButton(
          tooltip: 'Muat ulang',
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
          child: Text('Pengujian PASS tidak otomatis membuat charger '
              'siap dipakai. Persetujuan kesiapan terpisah dan diaudit.'),
        )),
        if (!CloudRuntime.shouldUseCloud)
          const Text('Fitur inspeksi lanjutan memerlukan akun Supabase Cloud.')
        else ...[
          if (busy) const LinearProgressIndicator(),
          if (pending != null) ...[
            Text('Operasi tertunda: ${pending!.action}',
                style: Theme.of(context).textTheme.titleMedium),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: busy ? null : retry,
                  child: const Text('Coba ulang operasi')),
              TextButton(onPressed: busy ? null : discardPending,
                  child: const Text('Batalkan operasi')),
            ]),
          ],
          if (errorMessage != null)
            Text(errorMessage!, style: TextStyle(
                color: Theme.of(context).colorScheme.error)),
          FutureBuilder<Map<String, dynamic>>(
            future: overview,
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                if (snapshot.hasError) {
                  return Text('Tidak dapat memuat: ${snapshot.error}');
                }
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              final readiness = data['readiness'] as Map<String, dynamic>?;
              final inspections = (data['inspections'] as List).cast<Map<String, dynamic>>();
              final repairs = (data['repairs'] as List).cast<Map<String, dynamic>>();
              final shortages = (data['shortages'] as List).cast<Map<String, dynamic>>();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  sectionTitle('Kesiapan Penggunaan'),
                  Card(child: ListTile(
                    leading: const Icon(Icons.verified_user_outlined),
                    title: Text(readiness?['status']?.toString() ?? 'Belum dinilai'),
                    subtitle: Text(readiness?['review_notes']?.toString() ?? 'Tidak ada keputusan kesiapan'),
                    trailing: TextButton(onPressed: busy || pending != null ? null : reviewReadiness,
                        child: const Text('Review')),
                  )),
                  sectionTitle('Pengujian Terakhir'),
                  FilledButton.icon(
                    onPressed: busy || pending != null ? null : recordInspection,
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Catat Pengujian'),
                  ),
                  if (inspections.isEmpty) const Text('Belum ada inspeksi.')
                  else for (final test in inspections)
                    Card(child: ListTile(
                      title: Text('Hasil: ${(test['result'] ?? '').toString().toUpperCase()}'),
                      subtitle: Text('SOP: ${test['procedure_reference'] ?? '-'}'
                          '\n${test['inspected_at'] ?? ''}'
                          '\n${test['notes'] ?? ''}'),
                      isThreeLine: true,
                    )),
                  sectionTitle('Pekerjaan Perbaikan'),
                  OutlinedButton.icon(
                    onPressed: busy || pending != null ? null : openRepair,
                    icon: const Icon(Icons.build_outlined),
                    label: const Text('Buka Perbaikan'),
                  ),
                  if (repairs.isEmpty) const Text('Belum ada pekerjaan perbaikan.')
                  else for (final repair in repairs)
                    Card(child: ListTile(
                      title: Text(repair['title']?.toString() ?? '-'),
                      subtitle: Text('Prioritas: ${repair['priority']} • Status: ${repair['status']}'),
                      trailing: ['completed','cancelled'].contains(repair['status'])
                          ? null : TextButton(
                              onPressed: busy || pending != null ? null : () => changeRepair(repair),
                              child: const Text('Ubah'),
                            ),
                    )),
                  sectionTitle('Komponen Kurang'),
                  OutlinedButton.icon(
                    onPressed: busy || pending != null ? null : reportShortage,
                    icon: const Icon(Icons.report_problem_outlined),
                    label: const Text('Laporkan Komponen Kurang'),
                  ),
                  if (shortages.isEmpty) const Text('Belum ada laporan kekurangan.')
                  else for (final item in shortages)
                    Card(child: ListTile(
                      title: Text(item['requested_name']?.toString() ?? '-'),
                      subtitle: Text('Kurang: ${item['required_quantity']} • ${item['status']}'),
                      trailing: ['resolved','cancelled'].contains(item['status'])
                          ? null : TextButton(
                              onPressed: busy || pending != null ? null : () => updateShortage(item),
                              child: const Text('Status'),
                            ),
                    )),
                ],
              );
            },
          ),
        ],
      ],
    ),
  );
}
