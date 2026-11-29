import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database.dart';

/// This is operator attribution on a shared offline device, NOT identity
/// authentication. Anyone with access to the device can choose an operator.
class LocalOperator {
  const LocalOperator({
    required this.id,
    required this.name,
    required this.role,
    required this.active,
  });

  final String id;
  final String name;
  final String role;
  final bool active;

  String get roleLabel => switch (role) {
        'admin' => 'Admin',
        'supervisor' => 'Supervisor',
        _ => 'Teknisi',
      };
}

final operatorRepositoryProvider = Provider<OperatorRepository>(
  (ref) => OperatorRepository(),
);

final operatorsProvider = FutureProvider<List<LocalOperator>>(
  (ref) => ref.read(operatorRepositoryProvider).list(),
);

final activeOperatorIdProvider = StateProvider<String?>((ref) => null);

final operatorSessionProvider = Provider<OperatorSession>(
  (ref) => OperatorSession(
    repository: ref.read(operatorRepositoryProvider),
    selectedId: () => ref.read(activeOperatorIdProvider),
  ),
);

class OperatorSession {
  const OperatorSession({required this.repository, required this.selectedId});

  final OperatorRepository repository;
  final String? Function() selectedId;

  Future<String> requireId() async {
    final id = selectedId();
    if (id == null) {
      throw StateError(
        'Pilih operator aktif pada Dashboard sebelum mengubah data.',
      );
    }
    final current = await repository.byId(id);
    if (current == null || !current.active) {
      throw StateError('Operator tidak tersedia. Pilih operator lagi.');
    }
    return current.id;
  }
}

class OperatorRepository {
  Future<List<LocalOperator>> list() async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.query('local_operators', orderBy: 'display_name COLLATE NOCASE ASC');
    return rows.map(_fromRow).toList(growable: false);
  }

  Future<LocalOperator?> byId(String id) async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(
      'local_operators',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  Future<LocalOperator> create({
    required String name,
    required String role,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 100) {
      throw ArgumentError('Nama operator wajib diisi, maksimal 100 karakter.');
    }
    if (!['technician', 'supervisor', 'admin'].contains(role)) {
      throw ArgumentError('Role tidak dikenali.');
    }
    final db = await LocalDatabase.instance.database;
    final operator = LocalOperator(
      id: const Uuid().v4(),
      name: trimmed,
      role: role,
      active: true,
    );
    await db.insert('local_operators', {
      'id': operator.id,
      'display_name': operator.name,
      'role': operator.role,
      'is_active': 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    return operator;
  }

  static LocalOperator _fromRow(Map<String, Object?> row) => LocalOperator(
        id: row['id'] as String,
        name: row['display_name'] as String,
        role: row['role'] as String,
        active: (row['is_active'] as int? ?? 0) == 1,
      );
}
