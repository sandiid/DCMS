import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../chargers/data/charger_repository.dart';
import '../../chargers/presentation/charger_list_screen.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import '../data/charger_import_repository.dart';
import '../data/xlsx_import_parser.dart';
import '../domain/charger_import_review.dart';

class ChargerImportScreen extends ConsumerStatefulWidget {
  const ChargerImportScreen({super.key});

  @override
  ConsumerState<ChargerImportScreen> createState() =>
      _ChargerImportScreenState();
}

class _ChargerImportScreenState extends ConsumerState<ChargerImportScreen> {
  List<XlsxImportSheet> sheets = [];
  List<Map<String, Object?>> existing = [];
  String? selectedSheet;
  Map<String, int?> mapping = {};
  ChargerImportReview? review;
  final selectedRows = <int>{};
  bool busy = false;
  String importOperationId = const Uuid().v4();
  String? errorMessage;

  XlsxImportSheet? get sheet {
    for (final value in sheets) {
      if (value.name == selectedSheet) return value;
    }
    return null;
  }

  void notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void refreshReview() {
    review = null;
    selectedRows.clear();
    errorMessage = null;
    final current = sheet;
    if (current == null || mapping['brand'] == null) return;
    try {
      review = ChargerImportReview.build(
        sheet: current,
        mapping: mapping,
        existing: existing,
      );
      for (final row in review!.rows) {
        if (row.status == ChargerImportStatus.ready) {
          selectedRows.add(row.rowNumber);
        }
      }
    } catch (error) {
      errorMessage = error.toString();
    }
  }

  Future<void> chooseFile() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final filePath = await FlutterFileDialog.pickFile(
        params: const OpenFileDialogParams(
          dialogType: OpenFileDialogType.document,
          fileExtensionsFilter: ['xlsx'],
          mimeTypesFilter: [
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'application/octet-stream',
          ],
          localOnly: true,
          copyFileToCacheDir: true,
        ),
      );
      if (filePath == null) return;

      final file = File(filePath);
      if (await file.length() > 3 * 1024 * 1024) {
        throw const FormatException('Batas ukuran file Excel adalah 3 MB.');
      }
      final parsed = XlsxImportParser.decode(await file.readAsBytes());
      final currentChargers = await ref.read(chargerRepositoryProvider).list();
      if (!mounted) return;

      setState(() {
        sheets = parsed;
        existing = currentChargers;
        importOperationId = const Uuid().v4();
        selectedSheet = parsed.first.name;
        mapping = ChargerImportFields.automatic(parsed.first.headers);
        refreshReview();
      });
      if (mapping['brand'] == null) {
        notify('Pilih kolom Merk secara manual terlebih dahulu.');
      }
    } catch (error) {
      notify('Gagal membaca Excel: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void selectSheet(String? name) {
    if (name == null) return;
    setState(() {
      selectedSheet = name;
      final current = sheet!;
      mapping = ChargerImportFields.automatic(current.headers);
      refreshReview();
    });
  }

  void mapField(String field, int? value) {
    setState(() {
      if (value != null && value >= 0) {
        for (final other in mapping.keys.toList()) {
          if (other != field && mapping[other] == value) {
            mapping[other] = null;
          }
        }
      }
      mapping[field] = value == null || value < 0 ? null : value;
      refreshReview();
    });
  }

  Future<void> importSelected() async {
    final rows = review?.rows
        .where((row) =>
            row.status == ChargerImportStatus.ready &&
            selectedRows.contains(row.rowNumber) &&
            row.draft != null)
        .map((row) => row.draft!)
        .toList();
    if (rows == null || rows.isEmpty || busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Konfirmasi Import Excel'),
        content: Text(
          'Import ${rows.length} charger baru?\n\n'
          'ID aset akan dibuat otomatis oleh DCMS. '
          'Baris duplikat dan tidak valid tidak akan diimpor. '
          'Pemilik dan lokasi dapat ditentukan sesudah import.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Import Sekarang'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => busy = true);
    try {
      final result =
          await ref.read(chargerImportRepositoryProvider).importRows(
            rows, operationId: importOperationId,
          );
      ref.invalidate(chargerListProvider);
      ref.invalidate(chargerCountProvider);
      if (!mounted) return;
      notify(
        'Import selesai: ${result.inserted} baru; '
        '${result.skippedDuplicates} duplikat dilewati.',
      );
      context.go('/chargers');
    } catch (error) {
      notify('Import dibatalkan tanpa menyimpan sebagian data: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentSheet = sheet;
    final ready = review?.ready ?? 0;
    final duplicates = review?.duplicates ?? 0;
    final invalid = review?.invalid ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import Excel Charger'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: busy ? null : () => context.go('/chargers'),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Pilih file .xlsx. Baris pertama setiap sheet harus '
                  'berisi judul kolom. Periksa data sebelum menyimpan.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy ? null : chooseFile,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('Pilih File Excel (.xlsx)'),
                ),
                if (busy) const LinearProgressIndicator(),
                if (currentSheet != null) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('sheet-$selectedSheet'),
                    value: selectedSheet,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Sheet Excel',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final entry in sheets)
                        DropdownMenuItem(
                          value: entry.name,
                          child: Text(entry.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: busy ? null : selectSheet,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Pemetaan Kolom',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Pilih kolom Excel untuk setiap field. Kolom Merk wajib. '
                    'Nomor CHG tidak diambil dari file.',
                  ),
                  const SizedBox(height: 10),
                  for (final item in ChargerImportFields.labels.entries) ...[
                    DropdownButtonFormField<int>(
                      key: ValueKey(
                        'map-${selectedSheet}-${item.key}-${mapping[item.key]}',
                      ),
                      value: mapping[item.key] ?? -1,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: item.value,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<int>(
                          value: -1,
                          child: Text('— Tidak digunakan —'),
                        ),
                        for (var i = 0; i < currentSheet.headers.length; i++)
                          DropdownMenuItem<int>(
                            value: i,
                            child: Text(
                              '${i + 1}. ${currentSheet.headers[i]}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => mapField(item.key, value),
                    ),
                    const SizedBox(height: 9),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    'Pratinjau Import',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (errorMessage != null)
                    Text(
                      errorMessage!,
                      style: const TextStyle(color: Colors.orangeAccent),
                    ),
                  if (review != null) ...[
                    Text(
                      'Siap: $ready • Duplikat: $duplicates • Tidak valid: $invalid',
                    ),
                    Row(
                      children: [
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                    selectedRows.addAll(
                                      review!.rows
                                          .where((r) => r.status == ChargerImportStatus.ready)
                                          .map((r) => r.rowNumber),
                                    );
                                  }),
                          child: const Text('Pilih Semua Valid'),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => setState(selectedRows.clear),
                          child: const Text('Kosongkan'),
                        ),
                      ],
                    ),
                    const Divider(),
                    for (final row in review!.rows)
                      Card(
                        child: CheckboxListTile(
                          value: selectedRows.contains(row.rowNumber),
                          onChanged: busy || row.status != ChargerImportStatus.ready
                              ? null
                              : (value) => setState(() {
                                    if (value == true) {
                                      selectedRows.add(row.rowNumber);
                                    } else {
                                      selectedRows.remove(row.rowNumber);
                                    }
                                  }),
                          title: Text(
                            'Baris ${row.rowNumber} • '
                            '${row.draft?.brand ?? 'Data tidak valid'}'
                            '${row.draft?.model.isNotEmpty == true ? ' — ${row.draft!.model}' : ''}',
                          ),
                          subtitle: Text(
                            '${row.draft?.serialNumber.isNotEmpty == true ? 'SN: ${row.draft!.serialNumber} • ' : ''}'
                            '${row.status == ChargerImportStatus.ready ? 'SIAP' : row.status == ChargerImportStatus.duplicate ? 'DUPLIKAT' : 'INVALID'}'
                            ' — ${row.message}',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                          isThreeLine: true,
                        ),
                      ),
                    const SizedBox(height: 14),
                    const Text(
                      'Catatan: File dengan serial numerik dapat kehilangan '
                      'angka nol di depan akibat format Excel. '
                      'Pastikan serial dan pemetaan sudah benar.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: busy || selectedRows.isEmpty
                      ? null
                      : importSelected,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text(
                    busy
                        ? 'Memproses...'
                        : 'Konfirmasi Import (${selectedRows.length})',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
