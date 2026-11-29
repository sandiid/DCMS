import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/cloud/cloud_runtime.dart';
import '../data/cloud_pilot_charger_repository.dart';

/// A separate online-only sandbox. Do not reuse for production cloud cutover.
class CloudPilotChargerScreen extends StatefulWidget {
  const CloudPilotChargerScreen({super.key, required this.organizationId});
  final String organizationId;

  @override
  State<CloudPilotChargerScreen> createState() => _CloudPilotChargerScreenState();
}

class _CloudPilotChargerScreenState extends State<CloudPilotChargerScreen> {
  final brand = TextEditingController();
  final model = TextEditingController();
  final serial = TextEditingController();
  final type = TextEditingController();
  final voltage = TextEditingController();
  final current = TextEditingController();
  final notes = TextEditingController();

  bool confirmedDummy = false;
  bool busy = false;
  String? errorMessage;
  String? pendingOperationId;
  PilotChargerDraft? pendingDraft;
  CloudPilotChargerResult? result;

  @override
  void dispose() {
    for (final controller in [brand, model, serial, type, voltage, current, notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  PilotChargerDraft get currentDraft => PilotChargerDraft(
        brand: brand.text,
        model: model.text,
        serialNumber: serial.text,
        chargerType: type.text,
        voltage: voltage.text,
        current: current.text,
        notes: notes.text,
      );

  void reset() {
    for (final controller in [brand, model, serial, type, voltage, current, notes]) {
      controller.clear();
    }
    setState(() {
      pendingOperationId = null;
      pendingDraft = null;
      result = null;
      errorMessage = null;
      confirmedDummy = false;
    });
  }

  Future<void> createOrRetry() async {
    final client = CloudRuntime.client;
    if (client == null || busy || result != null) return;
    if (!confirmedDummy) {
      setState(() => errorMessage = 'Konfirmasi bahwa ini hanya data dummy.');
      return;
    }
    final draft = pendingDraft ?? currentDraft;
    final validation = draft.validationError;
    if (validation != null) {
      setState(() => errorMessage = validation);
      return;
    }
    // If the request times out after the server commits, we retry the exact
    // same JSON payload and operation ID. The server returns the original ID.
    final opId = pendingOperationId ?? const Uuid().v4();
    setState(() {
      pendingOperationId = opId;
      pendingDraft = draft;
      busy = true;
      errorMessage = null;
    });
    try {
      final created = await CloudPilotChargerRepository(client).create(
        organizationId: widget.organizationId,
        operationId: opId,
        draft: draft,
      );
      if (!mounted) return;
      setState(() => result = created);
    } catch (error) {
      if (!mounted) return;
      setState(() => errorMessage =
          'Permintaan belum dikonfirmasi: $error. '
          'Jika jaringan terganggu, tekan Coba lagi agar charger tidak ganda.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> abandon() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Batalkan permintaan?'),
        content: const Text(
          'Jika koneksi terputus, charger mungkin SUDAH tercatat di server. '
          'Membatalkan operation ID lalu membuat permintaan baru berisiko '
          'menghasilkan dua charger. Periksa daftar charger cloud terlebih dahulu.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Lanjutkan retry')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('Batalkan request')),
        ],
      ),
    );
    if (!mounted || approved != true) return;
    reset();
  }

  Widget field(String label, TextEditingController controller,
      {TextInputType? inputType, int? lines}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          enabled: !busy && pendingOperationId == null,
          controller: controller,
          keyboardType: inputType,
          maxLines: lines ?? 1,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ready = CloudRuntime.client?.auth.currentSession != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrasi Charger Pilot'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/cloud'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('DCMS Pilot — ONLINE ONLY',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    'Gunakan data dummy, bukan aset nyata perusahaan. '
                    'Registrasi ini langsung masuk ke Supabase Pilot, '
                    'TIDAK masuk ke SQLite atau inventaris utama. '
                    'Jangan cetak label dari data pilot.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (!ready)
            const Text('Login ke Supabase Cloud sebelum mendaftarkan charger.')
          else if (result != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Charger dummy tersimpan di cloud',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    SelectableText(result!.assetCode,
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    SelectableText('UUID: ${result!.id}'),
                    const SizedBox(height: 8),
                    Text('Versi: ${result!.rowVersion} • '
                        '${result!.replayed ? 'Hasil retry berhasil dipulihkan' : 'Registrasi baru'}'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: reset,
              child: const Text('Buat data dummy berikutnya'),
            ),
            OutlinedButton(
              onPressed: () => context.go('/cloud'),
              child: const Text('Kembali ke daftar cloud'),
            ),
          ] else ...[
            field('Merk *', brand),
            field('Model', model),
            field('Serial Number', serial),
            field('Tipe Charger', type),
            field('Tegangan (V)', voltage,
                inputType: const TextInputType.numberWithOptions(decimal: true)),
            field('Arus (A)', current,
                inputType: const TextInputType.numberWithOptions(decimal: true)),
            field('Catatan', notes, lines: 3),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: confirmedDummy,
              onChanged: busy || pendingOperationId != null
                  ? null
                  : (value) => setState(() => confirmedDummy = value ?? false),
              title: const Text('Saya menggunakan data dummy, bukan charger perusahaan'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            if (pendingOperationId != null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Permintaan sebelumnya belum dikonfirmasi. '
                  'Data dikunci agar retry memakai operation ID yang sama.',
                ),
              ),
            if (errorMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(errorMessage!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            FilledButton.icon(
              onPressed: busy || !ready ? null : createOrRetry,
              icon: Icon(pendingOperationId == null ? Icons.cloud_upload : Icons.refresh),
              label: Text(pendingOperationId == null
                  ? 'Simpan charger dummy ke cloud'
                  : 'Coba lagi dengan operation ID yang sama'),
            ),
            if (pendingOperationId != null)
              OutlinedButton(
                onPressed: busy ? null : abandon,
                child: const Text('Batalkan permintaan (berisiko duplikasi)'),
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }
}
