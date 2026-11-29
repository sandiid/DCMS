import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/charger_repository.dart';
import '../domain/qr_label_document.dart';
import 'qr_label_preview_screen.dart';

class QrLabelSelectionScreen extends ConsumerStatefulWidget {
  const QrLabelSelectionScreen({super.key});

  @override
  ConsumerState<QrLabelSelectionScreen> createState() =>
      _QrLabelSelectionScreenState();
}

class _QrLabelSelectionScreenState
    extends ConsumerState<QrLabelSelectionScreen> {
  late Future<List<Map<String, Object?>>> chargerFuture;
  final selectedIds = <String>{};
  String filter = '';

  @override
  void initState() {
    super.initState();
    chargerFuture = ref.read(chargerRepositoryProvider).list();
  }

  void refresh() {
    setState(() {
      chargerFuture = ref.read(chargerRepositoryProvider).list();
      selectedIds.clear();
    });
  }

  void openPreview(List<Map<String, Object?>> allRows) {
    final selected = [
      for (final row in allRows)
        if (selectedIds.contains(row['id']))
          QrChargerLabel(
            id: row['id'] as String,
            assetCode: row['asset_code'] as String,
          ),
    ];
    if (selected.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QrLabelPreviewScreen(labels: List.unmodifiable(selected)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Cetak Label QR Charger'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.go('/chargers'),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Muat ulang daftar',
              onPressed: refresh,
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, Object?>>>(
          future: chargerFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Gagal memuat charger: ${snapshot.error}'));
            }
            final allRows = snapshot.data ?? [];
            final text = filter.trim().toLowerCase();
            final visibleRows = [
              for (final row in allRows)
                if (text.isEmpty ||
                    [
                      row['asset_code'],
                      row['brand'],
                      row['model'],
                      row['owner_name'],
                      row['location_name'],
                    ].any((value) =>
                        (value?.toString() ?? '').toLowerCase().contains(text)))
                  row,
            ];
            final validIds = allRows.map((row) => row['id'] as String).toSet();
            final selectedCount = selectedIds.intersection(validIds).length;
            final pages = (selectedCount + QrLabelDocument.labelsPerPage - 1) ~/
                QrLabelDocument.labelsPerPage;

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'Cari ID, merk, model, pemilik, lokasi',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => setState(() => filter = value),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: visibleRows.isEmpty
                            ? null
                            : () => setState(() {
                                  selectedIds.addAll(
                                    visibleRows.map((row) => row['id'] as String),
                                  );
                                }),
                        icon: const Icon(Icons.select_all),
                        label: const Text('Pilih hasil'),
                      ),
                      TextButton(
                        onPressed: selectedCount == 0
                            ? null
                            : () => setState(selectedIds.clear),
                        child: const Text('Kosongkan'),
                      ),
                      const Spacer(),
                      Text('${visibleRows.length} charger'),
                    ],
                  ),
                ),
                Expanded(
                  child: allRows.isEmpty
                      ? const Center(child: Text('Belum ada charger terdaftar.'))
                      : visibleRows.isEmpty
                          ? const Center(child: Text('Tidak ada charger yang cocok.'))
                          : ListView.builder(
                              itemCount: visibleRows.length,
                              itemBuilder: (context, index) {
                                final row = visibleRows[index];
                                final id = row['id'] as String;
                                final assetCode = row['asset_code'] as String;
                                final brand = row['brand'] as String? ?? '-';
                                final model = row['model'] as String?;
                                return CheckboxListTile(
                                  value: selectedIds.contains(id),
                                  controlAffinity: ListTileControlAffinity.leading,
                                  title: Text(assetCode),
                                  subtitle: Text(
                                    model == null || model.isEmpty
                                        ? brand
                                        : '$brand • $model',
                                  ),
                                  onChanged: (checked) => setState(() {
                                    if (checked == true) {
                                      selectedIds.add(id);
                                    } else {
                                      selectedIds.remove(id);
                                    }
                                  }),
                                );
                              },
                            ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '$selectedCount dipilih • $pages halaman A4 • '
                          '${QrLabelDocument.labelsPerPage} label/halaman',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: selectedCount == 0
                              ? null
                              : () => openPreview(allRows),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('Pratinjau, Ekspor & Cetak'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
}
