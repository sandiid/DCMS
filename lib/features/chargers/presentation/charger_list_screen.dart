import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../app/dcms_theme.dart';
import '../data/charger_repository.dart';
import '../data/charger_condition_repository.dart';
import '../domain/charger_condition.dart';
import '../domain/charger_report_document.dart';
import '../domain/charger_electrical_filter.dart';
import '../../../core/cloud/cloud_runtime.dart';

final chargerSearchProvider = StateProvider<String>((ref) => '');

final chargerListProvider = FutureProvider<List<Map<String, Object?>>>((ref) {
  final query = ref.watch(chargerSearchProvider);
  return ref.read(chargerRepositoryProvider).list(query: query);
});

/// Conditions are derived from audited workflow data, never entered by hand.
/// Auto-dispose ensures a fresh status read when reopening this inventory.
final chargerConditionMapProvider =
    FutureProvider.autoDispose<Map<String, ChargerCondition>>((ref) async {
  final chargers = await ref.watch(chargerListProvider.future);
  return const ChargerConditionRepository().forChargers(
    chargers.map((charger) => charger['id'] as String),
  );
});

final chargerEnrichedListProvider =
    FutureProvider.autoDispose<List<Map<String, Object?>>>((ref) async {
  final chargers = await ref.watch(chargerListProvider.future);
  final conditions = await ref.watch(chargerConditionMapProvider.future);
  return [
    for (final charger in chargers)
      {
        ...charger,
        'condition': conditions[charger['id']]!.key,
      },
  ];
});

final chargerConditionFilterProvider = StateProvider<ChargerCondition?>(
  (ref) => null,
);

/// Electrical filters run client-side on already authorized/paginated rows.
final chargerElectricalFilterProvider = StateProvider<ChargerElectricalFilter>(
  (ref) => const ChargerElectricalFilter(),
);

final chargerFilteredListProvider =
    Provider<AsyncValue<List<Map<String, Object?>>>>((ref) {
  final filter = ref.watch(chargerElectricalFilterProvider);
  final condition = ref.watch(chargerConditionFilterProvider);
  return ref.watch(chargerEnrichedListProvider).whenData((chargers) =>
      ChargerConditionResolver.applyFilter(filter.apply(chargers), condition));
});

class ChargerListScreen extends ConsumerStatefulWidget {
  const ChargerListScreen({super.key});

  @override
  ConsumerState<ChargerListScreen> createState() => _ChargerListScreenState();
}

class _ChargerListScreenState extends ConsumerState<ChargerListScreen> {
  late final TextEditingController _search;
  late final TextEditingController _voltage;
  late final TextEditingController _current;
  bool _reportBusy = false;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(chargerSearchProvider));
    final filter = ref.read(chargerElectricalFilterProvider);
    _voltage = TextEditingController(text: filter.voltage);
    _current = TextEditingController(text: filter.current);
  }

  @override
  void dispose() {
    _search.dispose();
    _voltage.dispose();
    _current.dispose();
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
    final filter = ref.read(chargerElectricalFilterProvider);
    final condition = ref.read(chargerConditionFilterProvider);
    if (query.isEmpty && !filter.isActive && condition == null) return false;

    final criteria = [
      if (query.isNotEmpty) 'Pencarian: $query',
      if (filter.isActive) filter.description,
      if (condition != null) 'Kondisi: ${condition.label}',
    ].join(' | ');

    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Pilih data laporan'),
        content: Text(
          'Filter aktif: $criteria.\n\n'
          'Ekspor semua charger atau hanya charger yang cocok '
          'dengan pencarian dan seluruh filter?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Semua Charger'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hasil Filter'),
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
    if (!ref.read(chargerElectricalFilterProvider).isValid) {
      _notify('Masukkan Volt dan Ampere berupa angka positif yang valid.');
      return;
    }
    final filtered = await _chooseReportScope();
    if (!mounted || filtered == null) return;

    final query = filtered ? ref.read(chargerSearchProvider).trim() : '';
    final filter = filtered
        ? ref.read(chargerElectricalFilterProvider)
        : const ChargerElectricalFilter();
    final conditionFilter = filtered
        ? ref.read(chargerConditionFilterProvider)
        : null;
    final now = DateTime.now();
    final scope = filtered
        ? [
            if (query.isNotEmpty) 'Pencarian: $query',
            if (filter.isActive) filter.description,
            if (conditionFilter != null)
              'Kondisi: ${conditionFilter.label}',
          ].join(' | ')
        : 'Semua charger';
    final source = CloudRuntime.shouldUseCloud
        ? 'DCMS Workshop (Supabase)'
        : 'Arsip SQLite lokal';

    setState(() => _reportBusy = true);
    try {
      // Fetch a fresh, RLS-scoped snapshot, not just the visible list.
      // Repository.list paginates Supabase results (including >1000 rows).
      final fetched = await ref.read(chargerRepositoryProvider)
          .list(query: query);
      final conditions = await const ChargerConditionRepository().forChargers(
        fetched.map((charger) => charger['id'] as String),
      );
      final enriched = [
        for (final charger in fetched)
          {...charger, 'condition': conditions[charger['id']]!.key},
      ];
      final chargers = ChargerConditionResolver.applyFilter(
        filter.apply(enriched),
        conditionFilter,
      );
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
    final voltage = charger['voltage']?.toString() ?? '-';
    final current = charger['current']?.toString() ?? '-';
    final condition = ChargerCondition.fromKey(charger['condition']);
    final conditionColor = switch (condition) {
      ChargerCondition.ready => Colors.greenAccent,
      ChargerCondition.rentalCustomer => Colors.lightBlueAccent,
      ChargerCondition.missingParts => Colors.amberAccent,
      ChargerCondition.needsRepair => Colors.redAccent,
      ChargerCondition.untested => DcmsPalette.secondary,
    };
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
                    'Spesifikasi: $voltage V  ·  $current A',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DcmsPalette.blueLight, fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Kondisi: ${condition.label}',
                    maxLines: 2,
                    style: TextStyle(
                      color: conditionColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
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
    final rows = ref.watch(chargerFilteredListProvider);
    final query = ref.watch(chargerSearchProvider);
    final filter = ref.watch(chargerElectricalFilterProvider);
    final conditionFilter = ref.watch(chargerConditionFilterProvider);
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _voltage,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Volt (V)',
                          hintText: 'Contoh: 48',
                          prefixIcon: const Icon(Icons.bolt_outlined),
                          errorText: filter.invalidVoltage
                              ? 'Angka harus > 0'
                              : null,
                        ),
                        onChanged: (value) {
                          final existing = ref.read(
                            chargerElectricalFilterProvider,
                          );
                          ref.read(
                            chargerElectricalFilterProvider.notifier,
                          ).state = existing.copyWith(voltage: value);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _current,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Ampere (A)',
                          hintText: 'Contoh: 100',
                          prefixIcon: const Icon(Icons.electric_bolt_outlined),
                          errorText: filter.invalidCurrent
                              ? 'Angka harus > 0'
                              : null,
                        ),
                        onChanged: (value) {
                          final existing = ref.read(
                            chargerElectricalFilterProvider,
                          );
                          ref.read(
                            chargerElectricalFilterProvider.notifier,
                          ).state = existing.copyWith(current: value);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Cocok persis. Boleh isi hanya Volt atau Ampere. '
                        'Gunakan koma atau titik untuk desimal.',
                        style: const TextStyle(
                          color: DcmsPalette.secondary, fontSize: 11,
                        ),
                      ),
                    ),
                    if (filter.isActive)
                      TextButton(
                        onPressed: () {
                          _voltage.clear();
                          _current.clear();
                          ref.read(
                            chargerElectricalFilterProvider.notifier,
                          ).state = const ChargerElectricalFilter();
                        },
                        child: const Text('Reset Filter'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<ChargerCondition>(
                  key: ValueKey('charger-condition-${conditionFilter?.key}'),
                  value: conditionFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Kondisi Charger',
                    prefixIcon: Icon(Icons.fact_check_outlined),
                  ),
                  hint: const Text('Semua kondisi'),
                  items: [
                    for (final condition in ChargerCondition.values)
                      DropdownMenuItem(
                        value: condition,
                        child: Text(
                          condition.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    ref.read(chargerConditionFilterProvider.notifier).state =
                        value;
                  },
                ),
                if (conditionFilter != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        ref.read(chargerConditionFilterProvider.notifier).state =
                            null;
                      },
                      child: const Text('Semua kondisi'),
                    ),
                  ),
                const SizedBox(height: 5),
                const Text(
                  'Kondisi berasal dari inspeksi, kekurangan part, repair, '
                  'lokasi, kepemilikan, dan persetujuan kesiapan oleh Supervisor/Admin.',
                  style: TextStyle(
                    fontSize: 11,
                    color: DcmsPalette.secondary,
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
                                query.trim().isEmpty &&
                                        !filter.isActive &&
                                        conditionFilter == null
                                  ? 'Belum ada charger terdaftar.'
                                  : !filter.isValid
                                    ? 'Perbaiki nilai Volt atau Ampere.'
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
