import 'dart:convert';

import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/chargers/domain/charger_report_document.dart';

void main() {
  final createdAt = DateTime.utc(2026, 11, 29, 7, 0);
  final sample = <Map<String, Object?>>[
    {
      'asset_code': 'CHG-0001',
      'brand': 'Contoh',
      'model': 'Model A',
      'serial_number': 'SN-001',
      'charger_type': 'HF',
      'voltage': 48,
      'current': 120.5,
      'owner_name': 'Workshop',
      'location_name': 'Rak A',
      'notes': '=HYPERLINK("https://invalid.example","unsafe")',
      'updated_at': '2026-11-29T07:00:00Z',
      'condition': 'ready',
    },
  ];

  test('XLSX report includes all charger fields as typed cells', () {
    final bytes = ChargerReportDocument.buildExcel(
      chargers: sample,
      generatedAt: createdAt,
      source: 'Unit Test',
      scope: 'Semua charger',
    );
    expect(bytes, isNotEmpty);
    expect(bytes.take(2), orderedEquals([0x50, 0x4b])); // ZIP container
    final workbook = Excel.decodeBytes(bytes);
    final sheet = workbook.tables['Laporan Charger'];
    expect(sheet, isNotNull);

    CellValue? at(String address) =>
        sheet!.cell(CellIndex.indexByString(address)).value;

    expect((at('B6') as TextCellValue).value, 'CHG-0001');
    expect((at('C6') as TextCellValue).value, 'Contoh');
    expect((at('G6') as IntCellValue).value, 48);
    expect((at('H6') as DoubleCellValue).value, 120.5);
    expect((at('I6') as TextCellValue).value, 'Workshop');
    expect((at('J6') as TextCellValue).value, 'Rak A');
    expect((at('M5') as TextCellValue).value, 'Kondisi Charger');
    expect((at('M6') as TextCellValue).value, 'Normal siap pakai');

    // Even when text starts with '=', never serialize a spreadsheet formula.
    expect(at('K6'), isA<TextCellValue>());
    expect((at('K6') as TextCellValue).value, startsWith('=HYPERLINK'));
  });

  test('XLSX report rejects empty rows and excessive dataset', () {
    expect(
      () => ChargerReportDocument.buildExcel(
        chargers: const [],
        generatedAt: createdAt,
        source: 'Test',
        scope: 'Semua',
      ),
      throwsStateError,
    );
    expect(
      () => ChargerReportDocument.buildExcel(
        chargers: List.filled(
          ChargerReportDocument.maxRows + 1,
          sample.first,
        ),
        generatedAt: createdAt,
        source: 'Test',
        scope: 'Semua',
      ),
      throwsStateError,
    );
  });

  test('Print report creates a real PDF for A4 layout', () async {
    final bytes = await ChargerReportDocument.buildPrintPdf(
      chargers: sample,
      generatedAt: createdAt,
      source: 'Unit Test',
      scope: 'Semua charger',
    );
    expect(bytes, isNotEmpty);
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
  });
}
