import 'dart:typed_data';

import 'package:excel_community/excel_community.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'charger_condition.dart';

/// Read-only, on-device snapshot of charger inventory for reporting.
/// The caller fetches all authorized rows; this class never mutates DCMS.
class ChargerReportDocument {
  const ChargerReportDocument._();

  static const maxRows = 5000;

  static const excelHeaders = <String>[
    'No', 'Kode Aset', 'Merk', 'Model', 'Nomor Seri', 'Jenis Charger',
    'Tegangan (V)', 'Arus (A)', 'Pemilik', 'Lokasi', 'Catatan',
    'Terakhir Diperbarui', 'Kondisi Charger',
  ];

  static void _validate(List<Map<String, Object?>> chargers) {
    if (chargers.isEmpty) {
      throw StateError('Tidak ada data charger untuk laporan.');
    }
    if (chargers.length > maxRows) {
      throw StateError(
        'Maksimal $maxRows charger per laporan. Gunakan pencarian untuk '
        'mempersempit hasil ekspor.',
      );
    }
  }

  static String _text(Object? value) {
    if (value == null) return '-';
    final text = value.toString().trim();
    return text.isEmpty ? '-' : text.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
  }

  static String _dateTime(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    final local = date.toLocal();
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  static String _updatedAt(Object? value) {
    if (value == null) return '-';
    final parsed = DateTime.tryParse(value.toString());
    return parsed == null ? _text(value) : _dateTime(parsed);
  }

  static CellValue _numberCell(Object? value) {
    if (value == null || value.toString().trim().isEmpty) {
      return TextCellValue('-');
    }
    final number = value is num ? value : num.tryParse(value.toString());
    if (number == null || !number.isFinite) {
      return TextCellValue(_text(value));
    }
    if (number == number.roundToDouble() &&
        number.abs() < 9007199254740991) {
      return IntCellValue(number.toInt());
    }
    return DoubleCellValue(number.toDouble());
  }

  static List<CellValue> _excelRow(Map<String, Object?> c, int index) => [
    IntCellValue(index + 1),
    TextCellValue(_text(c['asset_code'])),
    TextCellValue(_text(c['brand'])),
    TextCellValue(_text(c['model'])),
    TextCellValue(_text(c['serial_number'])),
    TextCellValue(_text(c['charger_type'])),
    _numberCell(c['voltage']),
    _numberCell(c['current']),
    TextCellValue(_text(c['owner_name'])),
    TextCellValue(_text(c['location_name'])),
    TextCellValue(_text(c['notes'])),
    TextCellValue(_updatedAt(c['updated_at'])),
    TextCellValue(ChargerCondition.fromKey(c['condition']).label),
  ];

  /// Produces real XLSX bytes, not a CSV file renamed to .xls.
  /// All database/user strings are TextCellValue, never FormulaCellValue.
  static Uint8List buildExcel({
    required List<Map<String, Object?>> chargers,
    required DateTime generatedAt,
    required String source,
    required String scope,
  }) {
    _validate(chargers);
    final workbook = Excel.createExcel();
    workbook.rename('Sheet1', 'Laporan Charger');
    final sheet = workbook['Laporan Charger'];

    final navy = ExcelColor.fromHexString('173253');
    final blue = ExcelColor.fromHexString('1756A9');
    final white = ExcelColor.fromHexString('FFFFFF');
    final light = ExcelColor.fromHexString('EAF2FC');
    final muted = ExcelColor.fromHexString('54657B');

    final titleStyle = CellStyle(
      backgroundColorHex: navy,
      fontColorHex: white,
      bold: true,
      fontSize: 17,
      verticalAlign: VerticalAlign.Center,
    );
    final metaStyle = CellStyle(
      fontColorHex: muted,
      fontSize: 10,
      verticalAlign: VerticalAlign.Center,
    );
    final headerStyle = CellStyle(
      backgroundColorHex: blue,
      fontColorHex: white,
      bold: true,
      textWrapping: TextWrapping.WrapText,
      verticalAlign: VerticalAlign.Center,
    );
    final evenStyle = CellStyle(
      backgroundColorHex: light,
      verticalAlign: VerticalAlign.Center,
      textWrapping: TextWrapping.WrapText,
    );
    final normalStyle = CellStyle(
      verticalAlign: VerticalAlign.Center,
      textWrapping: TextWrapping.WrapText,
    );

    void mergedText(int rowIndex, String value, CellStyle style) {
      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex),
        CellIndex.indexByColumnRow(columnIndex: excelHeaders.length - 1, rowIndex: rowIndex),
      );
      sheet.updateCell(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex),
        TextCellValue(value),
        cellStyle: style,
      );
    }

    mergedText(0, 'DCMS  |  LAPORAN INVENTARIS CHARGER', titleStyle);
    mergedText(1, 'Sumber: $source', metaStyle);
    mergedText(2, 'Tanggal: ${_dateTime(generatedAt)}  |  Jumlah: ${chargers.length} charger', metaStyle);
    mergedText(3, 'Lingkup: $scope  |  Dokumen internal - periksa sebelum dibagikan', metaStyle);

    sheet.setRowHeight(0, 34);
    sheet.setRowHeight(1, 22);
    sheet.setRowHeight(2, 22);
    sheet.setRowHeight(3, 23);
    sheet.setRowHeight(4, 35);
    const widths = <double>[7, 17, 19, 23, 23, 19, 15, 13, 25, 25, 44, 23, 26];
    for (var col = 0; col < widths.length; col++) {
      sheet.setColumnWidth(col, widths[col]);
      sheet.updateCell(
        CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 4),
        TextCellValue(excelHeaders[col]),
        cellStyle: headerStyle,
      );
    }

    for (var i = 0; i < chargers.length; i++) {
      final values = _excelRow(chargers[i], i);
      final style = i.isEven ? normalStyle : evenStyle;
      for (var col = 0; col < values.length; col++) {
        sheet.updateCell(
          CellIndex.indexByColumnRow(columnIndex: col, rowIndex: i + 5),
          values[col],
          cellStyle: style,
        );
      }
      sheet.setRowHeight(i + 5, 24);
    }
    workbook.setDefaultSheet('Laporan Charger');
    final bytes = workbook.save();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Gagal membuat file Excel charger.');
    }
    return Uint8List.fromList(bytes);
  }

  /// A4 landscape is generated for direct Android printing, while the
  /// XLSX file keeps all columns (including notes and update timestamp).
  static Future<Uint8List> buildPrintPdf({
    required List<Map<String, Object?>> chargers,
    required DateTime generatedAt,
    required String source,
    required String scope,
  }) async {
    _validate(chargers);
    final pdf = pw.Document(
      title: 'DCMS - Laporan Inventaris Charger',
      author: 'DCMS',
      compress: true,
    );
    const headers = <String>[
      'No', 'Kode Aset', 'Merk / Model', 'Nomor Seri', 'Jenis',
      'V / A', 'Pemilik', 'Lokasi', 'Kondisi',
    ];
    final data = <List<String>>[
      for (var i = 0; i < chargers.length; i++)
        [
          '${i + 1}',
          _text(chargers[i]['asset_code']),
          '${_text(chargers[i]['brand'])} / ${_text(chargers[i]['model'])}',
          _text(chargers[i]['serial_number']),
          _text(chargers[i]['charger_type']),
          '${_text(chargers[i]['voltage'])} V / ${_text(chargers[i]['current'])} A',
          _text(chargers[i]['owner_name']),
          _text(chargers[i]['location_name']),
          ChargerCondition.fromKey(chargers[i]['condition']).label,
        ],
    ];
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(26),
      maxPages: 200,
      header: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('DCMS | LAPORAN INVENTARIS CHARGER',
            style: pw.TextStyle(font: pw.Font.helveticaBold(), fontSize: 17)),
          pw.SizedBox(height: 5),
          pw.Text('Sumber: $source',
            style: const pw.TextStyle(fontSize: 9)),
          pw.Text('Tanggal: ${_dateTime(generatedAt)}  |  '
            'Jumlah: ${chargers.length} charger  |  Lingkup: $scope',
            style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 10),
        ],
      ),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'DCMS - Dokumen internal  |  Hal ${context.pageNumber} / ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
      ),
      build: (context) => [
        pw.Table.fromTextArray(
          headers: headers,
          data: data,
          headerCount: 1,
          headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
          headerStyle: pw.TextStyle(
            font: pw.Font.helveticaBold(),
            color: PdfColors.white,
            fontSize: 8,
          ),
          cellStyle: const pw.TextStyle(fontSize: 7.5),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
          oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          columnWidths: const {
            0: pw.FixedColumnWidth(22),
            1: pw.FixedColumnWidth(70),
            2: pw.FlexColumnWidth(1.6),
            3: pw.FlexColumnWidth(1.1),
            4: pw.FlexColumnWidth(0.8),
            5: pw.FlexColumnWidth(0.9),
            6: pw.FlexColumnWidth(1.1),
            7: pw.FlexColumnWidth(0.9),
            8: pw.FlexColumnWidth(1.25),
          },
        ),
      ],
    ));
    return pdf.save();
  }
}
