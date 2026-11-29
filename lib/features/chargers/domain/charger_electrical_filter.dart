/// Exact-match electrical specifications used by Charger inventory and reports.
/// Empty input means "no constraint". Invalid input matches nothing and should
/// be flagged by presentation before any export is attempted.
class ChargerElectricalFilter {
  const ChargerElectricalFilter({
    this.voltage = '',
    this.current = '',
  });

  final String voltage;
  final String current;

  ChargerElectricalFilter copyWith({String? voltage, String? current}) {
    return ChargerElectricalFilter(
      voltage: voltage ?? this.voltage,
      current: current ?? this.current,
    );
  }

  static double? _positiveNumber(String raw) {
    final input = raw.trim().replaceAll(',', '.');
    final parsed = double.tryParse(input);
    if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
    return parsed;
  }

  static double? _recordNumber(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  bool get hasVoltage => voltage.trim().isNotEmpty;
  bool get hasCurrent => current.trim().isNotEmpty;
  bool get isActive => hasVoltage || hasCurrent;
  bool get invalidVoltage => hasVoltage && _positiveNumber(voltage) == null;
  bool get invalidCurrent => hasCurrent && _positiveNumber(current) == null;
  bool get isValid => !invalidVoltage && !invalidCurrent;

  String get description {
    if (!isActive) return 'Semua spesifikasi';
    final parts = <String>[];
    if (hasVoltage) {
      parts.add('Volt: ${_positiveNumber(voltage)?.toString() ?? voltage} V');
    }
    if (hasCurrent) {
      parts.add('Ampere: ${_positiveNumber(current)?.toString() ?? current} A');
    }
    return parts.join('; ');
  }

  bool matches(Map<String, Object?> charger) {
    if (!isValid) return false;
    if (hasVoltage &&
        _recordNumber(charger['voltage']) != _positiveNumber(voltage)) {
      return false;
    }
    if (hasCurrent &&
        _recordNumber(charger['current']) != _positiveNumber(current)) {
      return false;
    }
    return true;
  }

  List<Map<String, Object?>> apply(
    List<Map<String, Object?>> chargers,
  ) {
    if (!isValid) return <Map<String, Object?>>[];
    if (!isActive) return chargers;
    return chargers.where(matches).toList(growable: false);
  }
}
