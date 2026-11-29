import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/import/data/xlsx_import_parser.dart';
import 'package:dcms/features/import/domain/charger_import_review.dart';

void main() {
  test('Pemetaan otomatis mengenali header Indonesia dan Inggris', () {
    final mapping = ChargerImportFields.automatic([
      'Merek', 'Model', 'S/N', 'Jenis Charger', 'Tegangan', 'Arus', 'Notes',
    ]);
    expect(mapping['brand'], 0);
    expect(mapping['model'], 1);
    expect(mapping['serial'], 2);
    expect(mapping['type'], 3);
    expect(mapping['voltage'], 4);
    expect(mapping['current'], 5);
    expect(mapping['notes'], 6);
  });

  test('Preview memisahkan siap, duplikat dan data tidak valid', () {
    const sheet = XlsxImportSheet(
      name: 'Data',
      headers: ['Merk', 'Model', 'Serial', 'Jenis', 'Volt', 'Amp'],
      rows: [
        XlsxImportRawRow(
          rowNumber: 2,
          cells: ['ACME', 'M10', 'SN-1', 'HF', '48 V', '100 A'],
        ),
        XlsxImportRawRow(
          rowNumber: 3,
          cells: ['acme', 'M10', 'sn-1', 'hf', '48', '100'],
        ),
        XlsxImportRawRow(
          rowNumber: 4,
          cells: ['', 'M11', 'SN-2', 'HF', '48', '100'],
        ),
        XlsxImportRawRow(
          rowNumber: 5,
          cells: ['BETA', 'X', '', 'Trafo', '24', '60'],
        ),
        XlsxImportRawRow(
          rowNumber: 6,
          cells: ['beta', 'X', '', 'Transformer', '24', '60'],
        ),
        XlsxImportRawRow(
          rowNumber: 7,
          cells: ['ACME', 'M12', 'SN-3', 'HF', '-24', '30'],
        ),
      ],
    );
    final review = ChargerImportReview.build(
      sheet: sheet,
      mapping: {
        'brand': 0, 'model': 1, 'serial': 2,
        'type': 3, 'voltage': 4, 'current': 5, 'notes': null,
      },
      existing: const [],
    );
    expect(review.ready, 2);
    expect(review.duplicates, 2);
    expect(review.invalid, 2);
    expect(review.rows.first.draft!.chargerType, 'hf');
    expect(review.rows.first.draft!.voltage, 48);
    expect(review.rows.first.draft!.current, 100);
    expect(review.rows[3].draft!.chargerType, 'transformer');
  });

  test('Deduplikasi terhadap database tidak mengandalkan ID aset', () {
    const sheet = XlsxImportSheet(
      name: 'Data',
      headers: ['Merk', 'Serial'],
      rows: [
        XlsxImportRawRow(rowNumber: 2, cells: ['acme', 'sn-01']),
        XlsxImportRawRow(rowNumber: 3, cells: ['ACME', 'sn-02']),
      ],
    );
    final review = ChargerImportReview.build(
      sheet: sheet,
      mapping: {'brand': 0, 'serial': 1},
      existing: const [
        {'brand': 'ACME', 'serial_number': 'SN-01'},
      ],
    );
    expect(review.duplicates, 1);
    expect(review.ready, 1);
    expect(review.rows.first.status, ChargerImportStatus.duplicate);
  });

  test('Kolom merk wajib dan satu sumber tidak boleh dipakai dua kali', () {
    const sheet = XlsxImportSheet(
      name: 'A', headers: ['Merk'], rows: [
        XlsxImportRawRow(rowNumber: 2, cells: ['A']),
      ],
    );
    expect(
      () => ChargerImportReview.build(
        sheet: sheet, mapping: {'model': 0}, existing: const [],
      ),
      throwsFormatException,
    );
    expect(
      () => ChargerImportReview.build(
        sheet: sheet,
        mapping: {'brand': 0, 'model': 0},
        existing: const [],
      ),
      throwsFormatException,
    );
  });
}
