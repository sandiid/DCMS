import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Immutable label content. The QR payload is identical to Charger Detail
/// and is interpreted by the existing DCMS scanner.
class QrChargerLabel {
  const QrChargerLabel({required this.id, required this.assetCode});

  final String id;
  final String assetCode;

  String get qrData => 'dcms:charger:$id';
}

/// A4 label sheets: 3 columns x 6 rows = 18 labels per page.
///
/// Physical sizes are expressed in millimeters, independent of printer DPI.
/// Layout is deliberately fixed to prevent accidental auto-pagination and
/// preserve stable cutter guides.
class QrLabelDocument {
  const QrLabelDocument._();

  static const columns = 3;
  static const rows = 6;
  static const labelsPerPage = columns * rows;
  static const marginHorizontalMm = 10.0;
  static const marginVerticalMm = 11.0;
  static const labelWidthMm = 60.0;
  static const labelHeightMm = 42.0;
  static const horizontalGapMm = 5.0;
  static const verticalGapMm = 3.5;

  static final _validUuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final _validAssetCode = RegExp(r'^CHG-[0-9]{4,}$');

  static List<List<QrChargerLabel>> pagesFor(List<QrChargerLabel> labels) {
    if (labels.isEmpty) throw ArgumentError('Pilih minimal satu charger.');
    final seen = <String>{};
    for (final item in labels) {
      if (!_validUuid.hasMatch(item.id) ||
          !_validAssetCode.hasMatch(item.assetCode) ||
          !seen.add(item.id)) {
        throw ArgumentError('ID charger/label tidak valid atau duplikat.');
      }
    }
    return [
      for (var start = 0; start < labels.length; start += labelsPerPage)
        labels.sublist(
          start,
          (start + labelsPerPage < labels.length)
              ? start + labelsPerPage
              : labels.length,
        ),
    ];
  }

  static pw.Widget _label(QrChargerLabel item) => pw.Container(
        width: labelWidthMm * PdfPageFormat.mm,
        height: labelHeightMm * PdfPageFormat.mm,
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey400, width: 0.45),
        ),
        padding: pw.EdgeInsets.all(2 * PdfPageFormat.mm),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: item.qrData,
              width: 28 * PdfPageFormat.mm,
              height: 28 * PdfPageFormat.mm,
              color: PdfColors.black,
              drawText: false,
            ),
            pw.SizedBox(height: 1.4 * PdfPageFormat.mm),
            pw.Text(
              item.assetCode,
              style: pw.TextStyle(
                font: pw.Font.helveticaBold(),
                fontSize: 10,
                color: PdfColors.black,
              ),
            ),
            pw.Text(
              'DCMS',
              style: pw.TextStyle(
                font: pw.Font.helvetica(),
                fontSize: 6.5,
                color: PdfColors.grey700,
              ),
            ),
          ],
        ),
      );

  /// Builds a multi-page PDF with all QR labels vector-rendered at fixed size.
  static Future<Uint8List> generate(List<QrChargerLabel> labels) async {
    final sheets = pagesFor(labels);
    final document = pw.Document(
      title: 'DCMS - Label QR Charger A4',
      author: 'DCMS',
      compress: true,
    );

    for (final sheet in sheets) {
      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (context) => pw.Padding(
            padding: pw.EdgeInsets.fromLTRB(
              marginHorizontalMm * PdfPageFormat.mm,
              marginVerticalMm * PdfPageFormat.mm,
              marginHorizontalMm * PdfPageFormat.mm,
              marginVerticalMm * PdfPageFormat.mm,
            ),
            child: pw.Column(
              children: [
                for (var rowIndex = 0; rowIndex < rows; rowIndex++) ...[
                  pw.Row(
                    children: [
                      for (var colIndex = 0; colIndex < columns; colIndex++) ...[
                        if (colIndex > 0)
                          pw.SizedBox(width: horizontalGapMm * PdfPageFormat.mm),
                        if (rowIndex * columns + colIndex < sheet.length)
                          _label(sheet[rowIndex * columns + colIndex])
                        else
                          pw.SizedBox(
                            width: labelWidthMm * PdfPageFormat.mm,
                            height: labelHeightMm * PdfPageFormat.mm,
                          ),
                      ],
                    ],
                  ),
                  if (rowIndex < rows - 1)
                    pw.SizedBox(height: verticalGapMm * PdfPageFormat.mm),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return document.save();
  }
}
