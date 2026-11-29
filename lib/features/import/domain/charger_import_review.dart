import '../data/xlsx_import_parser.dart';

/// Columns expected by charger registration. The importer does not import
/// external asset IDs: DCMS allocates immutable CHG-xxxx codes itself.
class ChargerImportFields {
  const ChargerImportFields._();

  static const labels = <String, String>{
    'brand': 'Merk *',
    'model': 'Model',
    'serial': 'Serial Number',
    'type': 'Jenis Charger',
    'voltage': 'Tegangan (V)',
    'current': 'Arus (A)',
    'notes': 'Catatan',
  };

  static const _aliases = <String, List<String>>{
    'brand': ['brand', 'merk', 'merek', 'manufacturer', 'pabrikan'],
    'model': ['model', 'tipe model', 'type model', 'model charger'],
    'serial': ['serial', 'serial number', 'no seri', 'nomor seri', 'sn', 's/n'],
    'type': ['jenis', 'jenis charger', 'charger type', 'teknologi charger'],
    'voltage': ['voltage', 'volt', 'tegangan', 'tegangan nominal', 'rated voltage'],
    'current': ['current', 'arus', 'ampere', 'amp', 'rated current'],
    'notes': ['notes', 'note', 'catatan', 'keterangan', 'remark'],
  };

  static Map<String, int?> automatic(List<String> headers) {
    final result = <String, int?>{
      for (final field in labels.keys) field: null,
    };
    final used = <int>{};
    for (final field in labels.keys) {
      final aliases = _aliases[field]!;
      for (var i = 0; i < headers.length; i++) {
        if (!used.contains(i) && aliases.contains(_normalize(headers[i]))) {
          result[field] = i;
          used.add(i);
          break;
        }
      }
    }
    return result;
  }

  static String _normalize(String value) => value.trim().toLowerCase()
      .replaceAll(RegExp(r'[_-]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
}

enum ChargerImportStatus { ready, duplicate, invalid }

class ChargerImportDraft {
  const ChargerImportDraft({
    required this.rowNumber,
    required this.brand,
    required this.model,
    required this.serialNumber,
    required this.chargerType,
    required this.voltage,
    required this.current,
    required this.notes,
  });

  final int rowNumber;
  final String brand;
  final String model;
  final String serialNumber;
  final String chargerType;
  final double? voltage;
  final double? current;
  final String notes;

  /// Strong match with a factory serial, otherwise a conservative possible
  /// duplicate based on model + both nominal electrical ratings.
  String? get identity {
    final b = _norm(brand);
    final serial = _norm(serialNumber);
    if (serial.isNotEmpty) return 'serial|$b|$serial';
    final m = _norm(model);
    if (m.isNotEmpty && voltage != null && current != null) {
      return 'spec|$b|$m|${voltage!.toStringAsFixed(3)}|${current!.toStringAsFixed(3)}';
    }
    return null;
  }

  static String _norm(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static String? fingerprintExisting(Map<String, Object?> row) {
    final draft = ChargerImportDraft(
      rowNumber: 0,
      brand: row['brand'] as String? ?? '',
      model: row['model'] as String? ?? '',
      serialNumber: row['serial_number'] as String? ?? '',
      chargerType: '',
      voltage: (row['voltage'] as num?)?.toDouble(),
      current: (row['current'] as num?)?.toDouble(),
      notes: '',
    );
    return draft.identity;
  }
}

class ChargerImportReviewRow {
  const ChargerImportReviewRow({
    required this.rowNumber,
    required this.draft,
    required this.status,
    required this.message,
  });

  final int rowNumber;
  final ChargerImportDraft? draft;
  final ChargerImportStatus status;
  final String message;
}

class ChargerImportReview {
  const ChargerImportReview(this.rows);

  final List<ChargerImportReviewRow> rows;

  int get ready =>
      rows.where((row) => row.status == ChargerImportStatus.ready).length;
  int get duplicates =>
      rows.where((row) => row.status == ChargerImportStatus.duplicate).length;
  int get invalid =>
      rows.where((row) => row.status == ChargerImportStatus.invalid).length;

  static ChargerImportReview build({
    required XlsxImportSheet sheet,
    required Map<String, int?> mapping,
    required List<Map<String, Object?>> existing,
  }) {
    final brandIndex = mapping['brand'];
    if (brandIndex == null) {
      throw const FormatException('Petakan kolom Merk terlebih dahulu.');
    }
    final indexes = mapping.values.whereType<int>().toList();
    if (indexes.toSet().length != indexes.length) {
      throw const FormatException('Satu kolom Excel hanya boleh dipetakan satu kali.');
    }
    if (indexes.any((value) => value < 0 || value >= sheet.headers.length)) {
      throw const FormatException('Pemetaan kolom di luar batas sheet.');
    }
    final seen = <String>{};
    for (final row in existing) {
      final key = ChargerImportDraft.fingerprintExisting(row);
      if (key != null) seen.add(key);
    }
    final result = <ChargerImportReviewRow>[];

    for (final raw in sheet.rows) {
      final brand = raw.at(brandIndex);
      final model = raw.at(mapping['model']);
      final serial = raw.at(mapping['serial']);
      final rawVoltage = raw.at(mapping['voltage']);
      final rawCurrent = raw.at(mapping['current']);
      final rawType = raw.at(mapping['type']);
      final issues = <String>[];

      if (brand.isEmpty) issues.add('Merk kosong');
      if (brand.length > 120 || model.length > 120 || serial.length > 120) {
        issues.add('Teks terlalu panjang');
      }
      final voltage = _number(rawVoltage, 'V', issues);
      final current = _number(rawCurrent, 'A', issues);

      final type = _chargerType(rawType);
      if (type == null) issues.add('Jenis charger tidak dikenali: $rawType');

      final notes = raw.at(mapping['notes']);
      if (notes.length > 2000) issues.add('Catatan terlalu panjang');

      if (issues.isNotEmpty) {
        result.add(ChargerImportReviewRow(
          rowNumber: raw.rowNumber,
          draft: null,
          status: ChargerImportStatus.invalid,
          message: issues.join('; '),
        ));
        continue;
      }

      final draft = ChargerImportDraft(
        rowNumber: raw.rowNumber,
        brand: brand,
        model: model,
        serialNumber: serial,
        chargerType: type!,
        voltage: voltage,
        current: current,
        notes: notes,
      );
      final key = draft.identity;
      if (key != null && !seen.add(key)) {
        result.add(ChargerImportReviewRow(
          rowNumber: raw.rowNumber,
          draft: draft,
          status: ChargerImportStatus.duplicate,
          message: serial.isNotEmpty
              ? 'Serial dan merk sudah ada (database/Excel)'
              : 'Kemungkinan duplikat: merk, model, V dan A sama',
        ));
      } else {
        result.add(ChargerImportReviewRow(
          rowNumber: raw.rowNumber,
          draft: draft,
          status: ChargerImportStatus.ready,
          message: serial.isEmpty
              ? 'Tanpa serial — periksa fisik untuk memastikan bukan duplikat'
              : 'Siap diimpor',
        ));
      }
    }
    return ChargerImportReview(result);
  }

  static double? _number(String value, String unit, List<String> issues) {
    if (value.isEmpty) return null;
    final withoutUnit = value.trim().replaceFirst(
      RegExp(unit == 'V' ? r'\s*(v|volt)$' : r'\s*(a|amp|ampere)$',
          caseSensitive: false),
      '',
    );
    final parsed = double.tryParse(withoutUnit.replaceAll(',', '.'));
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      issues.add('Nilai $unit tidak valid: $value');
    }
    return parsed;
  }

  static String? _chargerType(String raw) {
    final value = raw.trim().toLowerCase();
    if (value.isEmpty || ['unknown', 'belum diketahui', '-', 'n/a'].contains(value)) {
      return 'unknown';
    }
    if (['hf', 'high frequency', 'high-frequency', 'switching'].contains(value)) {
      return 'hf';
    }
    if (['transformer', 'trafo', 'konvensional', 'conventional'].contains(value)) {
      return 'transformer';
    }
    return null;
  }
}
