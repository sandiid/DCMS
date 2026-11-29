import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../domain/qr_label_document.dart';

class QrLabelPreviewScreen extends StatefulWidget {
  const QrLabelPreviewScreen({super.key, required this.labels});

  final List<QrChargerLabel> labels;

  @override
  State<QrLabelPreviewScreen> createState() => _QrLabelPreviewScreenState();
}

class _QrLabelPreviewScreenState extends State<QrLabelPreviewScreen> {
  late final Future<Uint8List> pdfFuture;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    pdfFuture = QrLabelDocument.generate(widget.labels);
  }

  void notify(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String get fileName {
    final now = DateTime.now();
    final date = '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    return 'DCMS-Label-QR-A4-$date.pdf';
  }

  Future<void> exportPdf() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await pdfFuture;
      final path = await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(
          data: bytes,
          fileName: fileName,
          mimeTypesFilter: const ['application/pdf'],
          localOnly: true,
        ),
      );
      notify(path == null ? 'Ekspor PDF dibatalkan.' : 'PDF berhasil disimpan.');
    } catch (error) {
      notify('Ekspor PDF gagal: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> printPdf() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await pdfFuture;
      // The PDF is already fixed to A4; the printer's selected paper
      // should also be A4 with 100% scale (Actual Size).
      await Printing.layoutPdf(
        name: fileName,
        format: PdfPageFormat.a4,
        onLayout: (_) async => bytes,
      );
      // Returning from the Android print dialog does not guarantee
      // that the physical printer finished printing.
    } catch (error) {
      notify('Gagal membuka dialog cetak: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.labels.length;
    final pages = (count + QrLabelDocument.labelsPerPage - 1) ~/
        QrLabelDocument.labelsPerPage;
    return Scaffold(
      appBar: AppBar(title: const Text('Pratinjau Label A4')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '$count label • $pages halaman A4 • 3 kolom × 6 baris',
              textAlign: TextAlign.center,
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Cetak pada A4, skala 100% (ukuran aktual), '
              'tanpa Fit to Page. Uji satu halaman dahulu.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            child: PdfPreview(
              build: (_) => pdfFuture,
              initialPageFormat: PdfPageFormat.a4,
              allowPrinting: false,
              allowSharing: false,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
              pdfFileName: fileName,
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : exportPdf,
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Ekspor PDF'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy ? null : printPdf,
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Cetak A4'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
