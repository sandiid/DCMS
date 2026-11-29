import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../app/dcms_theme.dart';
import '../data/charger_repository.dart';
import '../domain/charger_report_document.dart';
import '../../../core/cloud/cloud_runtime.dart';

final chargerSearchProvider = StateProvider<String>((ref) => '');

final chargerListProvider = FutureProvider<List<Map<String, Object?>>>((ref) {
  final query = ref.watch(chargerSearchProvider);
  return ref.read(chargerRepositoryProvider).list(query: query);
});

class ChargerListScreen extends ConsumerStatefulWidget {
  const ChargerListScreen({super.key});

  @override
  ConsumerState<ChargerListScreen> createState() => _ChargerListScreenState();
}

class _ChargerListScreenState extends ConsumerState<ChargerListScreen> {
  late final TextEditingController _search;
  bool _reportBusy = false;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(chargerSearchProvider));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    ref.invalidate(chargerListProvider);
    try {
      await ref.read(chargerListProvider.future);
    } catch (_) {
      // The loading/error widget is the source of UI error reporting.
    }
  }

  Future<bool?> _chooseReportScope() async {
    final query = ref.read(chargerSearchProvider).trim();
    if (query.isEmpty) return false;

    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Pilih data laporan'),
        content: Text(
          'Ada pencarian aktif: "$query".\n'
          'Ekspor semua charger atau hanya yang cocok dengan pencarian?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Semua Charger'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hasil Pencarian'),
          ),
        ],
      ),
    );
  }

  String _reportFileName(DateTime at, String extension) {
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${at.year}${two(at.month)}${two(at.day)}'
        '-${two(at.hour)}${two(at.minute)}';
    return 'DCMS-Laporan-Charger-$stamp.$extension';
  }

  Future<void> _exportReport({required bool printDirectly}) async {
    if (_reportBusy) return;
    final filtered = await _chooseReportScope();
    if (!mounted || filtered == null) return;

    final query = filtered ? ref.read(chargerSearchProvider).trim() : '';
    final now = DateTime.now();
    final scope = filtered ? 'Pencarian: $query' : 'Semua charger';
    final source = CloudRuntime.shouldUseCloud
        ? 'DCMS Workshop (Supabase)'
        : 'Arsip SQLite lokal';

    setState(() => _reportBusy = true);
    try {
      // Fetch a fresh, RLS-scoped snapshot, not just the visible list.
      // Repository.list paginates Supabase results (including >1000 rows).
      final chargers = await ref.read(chargerRepositoryProvider)
          .list(query: query);
      if (!mounted) return;
      if (chargers.isEmpty) {
        _notify('Tidak ada charger untuk diekspor.');
        return;
      }

      if (printDirectly) {
        final bytes = await ChargerReportDocument.buildPrintPdf(
          chargers: chargers,
          generatedAt: now,
          source: source,
          scope: scope,
        );
        await Printing.layoutPdf(
          name: _reportFileName(now, 'pdf'),
          format: PdfPageFormat.a4.landscape,
          onLayout: (_) async => bytes,
        );
        // Opening the printer dialog does not prove physical printing finished.
      } else {
        final bytes = ChargerReportDocument.buildExcel(
          chargers: chargers,
          generatedAt: now,
          source: source,
          scope: scope,
        );
        final saved = await FlutterFileDialog.saveFile(
          params: SaveFileDialogParams(
            data: bytes,
            fileName: _reportFileName(now, 'xlsx'),
            mimeTypesFilter: const [
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ],
            localOnly: true,
          ),
        );
        if (saved == null) {
          _notify('Penyimpanan Excel dibatalkan.');
        } else {
          _notify('Laporan Excel berisi ${chargers.length} charger tersimpan.');
        }
      }
    } catch (error) {
      _notify('Gagal membuat laporan: $error');
    } finally {
      if (mounted) setState(() => _reportBusy = false);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _chargerCard(Map<String, Object?> charger) {
    final id = charger['id'] as String;
    final code = charger['asset_code']?.toString() ?? 'CHG-????';
    final brand = charger['brand']?.toString() ?? 'Merk tidak diketahui';
    final model = charger['model']?.toString() ?? '';
    final owner = charger['owner_name']?.toString() ?? 'Belum ditentukan';
    final location = charger['location_name']?.toString() ?? 'Belum ditentukan';
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.go('/chargers/$id'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 50,
                decoration: BoxDecoration(
                  color: DcmsPalette.surfaceRaised,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.battery_charging_full,
                  color: DcmsPalette.blueLight, size: 26),
              ),
              const SizedBox(width: 13),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(code, style: const TextStyle(
                    color: DcmsPalette.blueLight,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  )),
                  const SizedBox(height: 4),
                  Text(
                    model.isEmpty ? brand : '$brand · $model',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    'Pemilik: $owner',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DcmsPalette.secondary, fontSize: 11,
                    ),
                  ),
                  Text(
                    'Lokasi: $location',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DcmsPalette.secondary, fontSize: 11,
                    ),
                  ),
                ],
              )),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: DcmsPalette.secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(chargerListProvider);
    final query = ref.watch(chargerSearchProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Data Charger'),
        actions: [
          IconButton(
            tooltip: 'Import Excel',
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: () => context.go('/chargers/import'),
          ),
          IconButton(
            tooltip: 'Cetak label QR',
            icon: const Icon(Icons.print_outlined),
            onPressed: () => context.go('/chargers/labels'),
          ),
          IconButton(
            tooltip: 'Pindai QR',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => context.go('/scan'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go('/chargers/new'),
        icon: const Icon(Icons.add),
        label: const Text('Tambah Charger'),
        backgroundColor: DcmsPalette.blue,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 120),
              children: [
                const Text('INVENTARIS WORKSHOP', style: TextStyle(
                  letterSpacing: 1.5,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: DcmsPalette.blueLight,
                )),
                const SizedBox(height: 9),
                Text('Kelola Data Charger', style: Theme.of(context)
                    .textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    )),
                const SizedBox(height: 6),
                const Text(
                  'Cari, periksa detail, perbarui, dan cetak label QR aset.',
                  style: TextStyle(
                    color: DcmsPalette.secondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 19),
                TextField(
                  controller: _search,
                  onChanged: (value) => ref.read(
                    chargerSearchProvider.notifier,
                  ).state = value,
                  decoration: InputDecoration(
                    hintText: 'Cari kode, merk, model, serial, lokasi...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: query.isEmpty ? null : IconButton(
                      tooltip: 'Hapus pencarian',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        ref.read(chargerSearchProvider.notifier).state = '';
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _reportBusy
                          ? null
                          : () => _exportReport(printDirectly: false),
                      icon: const Icon(Icons.file_download_outlined),
                      label: const Text('Export Excel'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _reportBusy
                          ? null
                          : () => _exportReport(printDirectly: true),
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Cetak Laporan A4'),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                const Text(
                  'Excel (.xlsx) untuk diolah; cetak langsung via PDF A4 landscape.',
                  style: TextStyle(
                    color: DcmsPalette.secondary,
                    fontSize: 11,
                  ),
                ),
                if (_reportBusy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Mengambil data dan membuat laporan...'),
                  ),
                ],
                const SizedBox(height: 17),
                rows.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(26),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, stack) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.cloud_off_outlined,
                            color: DcmsPalette.amber,
                          ),
                          const SizedBox(height: 10),
                          Text('Inventaris belum dapat dibaca: $error',
                            textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _reload,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Muat Ulang'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (chargers) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Daftar Aset',
                            style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700,
                            )),
                          Text('${chargers.length} charger',
                            style: const TextStyle(
                              fontSize: 12,
                              color: DcmsPalette.secondary,
                            )),
                        ],
                      ),
                      const SizedBox(height: 11),
                      if (chargers.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 38,
                            ),
                            child: Column(children: [
                              const Icon(
                                Icons.inventory_2_outlined,
                                size: 42,
                                color: DcmsPalette.secondary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                query.trim().isEmpty
                                  ? 'Belum ada charger terdaftar.'
                                  : 'Tidak ada charger yang cocok.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Data utama tersimpan pada DCMS Workshop.',
                                style: TextStyle(
                                  color: DcmsPalette.secondary,
                                  fontSize: 12,
                                ),
                              ),
                            ]),
                          ),
                        ),
                      for (final charger in chargers) ...[
                        _chargerCard(charger),
                        const SizedBox(height: 9),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
