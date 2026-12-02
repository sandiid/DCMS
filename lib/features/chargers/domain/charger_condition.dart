/// The five operational condition labels requested for DCMS inventory.
/// This is a read-only projection of audited inspection/readiness/repair/parts
/// workflow, NOT a user-editable replacement for Supervisor approval.
enum ChargerCondition {
  untested('untested', 'Belum di test'),
  ready('ready', 'Normal siap pakai'),
  missingParts('missing_parts', 'Normal tapi kurang part'),
  needsRepair('needs_repair', 'Rusak/butuh repair'),
  rentalCustomer('normal_rental_customer', 'Normal, Di Rental Customer');

  const ChargerCondition(this.key, this.label);
  final String key;
  final String label;

  static ChargerCondition fromKey(Object? value) {
    for (final condition in values) {
      if (condition.key == value) return condition;
    }
    throw StateError('Kondisi charger tidak tersedia atau tidak valid: $value');
  }
}

class ChargerConditionEvidence {
  const ChargerConditionEvidence({
    this.inspections = const [],
    this.repairs = const [],
    this.shortages = const [],
    this.readiness,
    this.ownerType,
    this.locationType,
  });

  final List<Map<String, dynamic>> inspections;
  final List<Map<String, dynamic>> repairs;
  final List<Map<String, dynamic>> shortages;
  final Map<String, dynamic>? readiness;
  final String? ownerType;
  final String? locationType;
}

class ChargerConditionResolver {
  const ChargerConditionResolver._();

  static bool _activeRepair(Map<String, dynamic> item) =>
      item['status'] != 'completed' && item['status'] != 'cancelled';

  static bool _activeShortage(Map<String, dynamic> item) =>
      item['status'] != 'resolved' && item['status'] != 'cancelled';

  static DateTime? _date(Object? input) =>
      input == null ? null : DateTime.tryParse(input.toString());

  static int _latestFirst(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    final at = _date(a['inspected_at'])?.toUtc();
    final bt = _date(b['inspected_at'])?.toUtc();
    if (at != null && bt != null) {
      final t = bt.compareTo(at);
      if (t != 0) return t;
    }
    // Server sorts by (inspected_at DESC, id DESC).
    return (b['id']?.toString() ?? '').compareTo(a['id']?.toString() ?? '');
  }

  static ChargerCondition resolve(ChargerConditionEvidence evidence) {
    final inspections = [...evidence.inspections]..sort(_latestFirst);
    final latest = inspections.isEmpty ? null : inspections.first;
    final hasRepair = evidence.repairs.any(_activeRepair);
    final hasShortage = evidence.shortages.any(_activeShortage);

    // Faults and active repairs take priority over any historical PASS.
    if (hasRepair || latest?['result'] == 'fail') {
      return ChargerCondition.needsRepair;
    }

    final hasCurrentPass = latest?['result'] == 'pass' &&
        latest?['compatibility_confirmed'] == true;
    final latestTime = _date(latest?['inspected_at']);
    final repairAfterInspection = latestTime == null || evidence.repairs.any(
      (repair) {
        if (repair['status'] != 'completed') return false;
        final finished = _date(repair['updated_at']);
        return finished == null || finished.isAfter(latestTime);
      },
    );

    if (hasCurrentPass && !repairAfterInspection && hasShortage) {
      return ChargerCondition.missingParts;
    }

    // "Normal siap pakai" must never be inferred from PASS alone.
    // Only a server-accepted Supervisor/Admin readiness decision qualifies.
    if (hasCurrentPass &&
        !hasShortage &&
        !hasRepair &&
        !repairAfterInspection &&
        evidence.readiness?['status'] == 'ready_for_use') {
      return evidence.ownerType == 'company' &&
              evidence.locationType == 'customer_site'
          ? ChargerCondition.rentalCustomer
          : ChargerCondition.ready;
    }

    // Conservative "not yet verified for release" fallback. In the UI we
    // explain that a PASS awaiting review is also placed in this bucket.
    return ChargerCondition.untested;
  }

  static List<Map<String, Object?>> applyFilter(
    List<Map<String, Object?>> rows,
    ChargerCondition? condition,
  ) {
    if (condition == null) return rows;
    return rows.where((row) =>
        ChargerCondition.fromKey(row['condition']) == condition).toList();
  }
}
