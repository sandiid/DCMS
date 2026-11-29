import 'package:excel_community/excel_community.dart';

/// The importer only accepts XLSX worksheets with a header in the first row.
/// It never evaluates spreadsheet formulas, macros, or external data links.
class XlsxImportSheet {
  const XlsxImportSheet({
    required this.name,
    required this.headers,
    required this.rows,
  });

  final String name;
  final List<String> headers;
  final List<XlsxImportRawRow> rows;
}

class XlsxImportRawRow {
  const XlsxImportRawRow({required this.rowNumber, required this.cells});

  /// Human-readable Excel row number (1-based).
  final int rowNumber;
  final List<String> cells;

  String at(int? column) {
    if (column == null || column < 0 || column >= cells.length) return '';
    return cells[column].trim();
  }
}

class XlsxImportParser {
  const XlsxImportParser._();

  static const maxRows = 500;
  static const maxColumns = 30;

  static List<XlsxImportSheet> decode(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > 3 * 1024 * 1024) {
      throw const FormatException('File XLSX harus berukuran 1 byte sampai 3 MB.');
    }

    final workbook = Excel.decodeBytes(bytes);
    final result = <XlsxImportSheet>[];
    for (final entry in workbook.tables.entries) {
      final sheet = entry.value;
      if (sheet.maxColumns > maxColumns || sheet.maxRows > maxRows + 1) {
        throw FormatException(
          'Sheet "${entry.key}" terlalu besar. Batas: '
          '$maxRows baris data dan $maxColumns kolom.',
        );
      }

      final allRows = sheet.rows;
      if (allRows.isEmpty) continue;
      final headerValues = allRows.first
          .map((cell) => _valueToText(cell?.value))
          .toList(growable: false);
      final columnCount = sheet.maxColumns;
      final headers = [
        for (var i = 0; i < columnCount; i++)
          i < headerValues.length && headerValues[i].trim().isNotEmpty
              ? headerValues[i].trim()
              : 'Kolom ${i + 1}',
      ];
      final rows = <XlsxImportRawRow>[];
      for (var i = 1; i < allRows.length; i++) {
        final cells = allRows[i].map((cell) => _valueToText(cell?.value)).toList();
        if (cells.every((value) => value.trim().isEmpty)) continue;
        rows.add(XlsxImportRawRow(rowNumber: i + 1, cells: cells));
      }
      if (rows.isEmpty) continue;
      result.add(XlsxImportSheet(
        name: entry.key,
        headers: headers,
        rows: rows,
      ));
    }

    if (result.isEmpty) {
      throw const FormatException(
        'Tidak ada sheet dengan baris data. '
        'Pastikan baris pertama berisi judul kolom.',
      );
    }
    return result;
  }

  static String _valueToText(CellValue? value) => switch (value) {
        null => '',
        TextCellValue() => value.value.toString(),
        IntCellValue() => value.value.toString(),
        DoubleCellValue() => value.value.toString(),
        BoolCellValue() => value.value ? 'true' : 'false',
        FormulaCellValue() => '', // Never execute/import formulas.
        DateCellValue() => value.asDateTimeLocal().toIso8601String(),
        DateTimeCellValue() => value.asDateTimeLocal().toIso8601String(),
        TimeCellValue() => value.asDuration().toString(),
      };
}
