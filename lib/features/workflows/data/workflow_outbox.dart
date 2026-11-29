import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

/// Separate outbox from legacy dcms.db. No historical charger row is modified.
///
/// The queue stores *unconfirmed workflow commands*, not completed results.
/// Server-side operation UUIDs make retries safe after app process kills.
/// Data are in Android app-private SQLite; a corporate rollout must evaluate
/// device encryption, Android backup policies and membership revocation.
class PendingWorkflowCommand {
  const PendingWorkflowCommand({
    required this.id,
    required this.actorId,
    required this.organizationId,
    required this.action,
    required this.fields,
    required this.createdAt,
  });

  final String id;
  final String actorId;
  final String organizationId;
  final String action;
  final Map<String, dynamic> fields;
  final String createdAt;

  factory PendingWorkflowCommand.fromRow(Map<String, Object?> row) =>
      PendingWorkflowCommand(
        id: row['id'] as String,
        actorId: row['actor_id'] as String,
        organizationId: row['organization_id'] as String,
        action: row['action'] as String,
        fields: Map<String, dynamic>.from(
          jsonDecode(row['payload_json'] as String) as Map,
        ),
        createdAt: row['created_at'] as String,
      );
}

class WorkflowOutbox {
  WorkflowOutbox._();
  static final WorkflowOutbox instance = WorkflowOutbox._();

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbPath = path.join(
      await getDatabasesPath(), 'dcms_workflow_outbox.db',
    );
    _database = await openDatabase(
      dbPath,
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys=ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE workflow_outbox (
            id TEXT PRIMARY KEY,
            actor_id TEXT NOT NULL,
            organization_id TEXT NOT NULL,
            action TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_workflow_actor ON workflow_outbox(actor_id,created_at)');
        await db.execute('''
          CREATE TABLE workshop_membership_cache (
            actor_id TEXT PRIMARY KEY,
            organization_id TEXT NOT NULL,
            validated_at TEXT NOT NULL
          )
        ''');
      },
    );
    return _database!;
  }

  Future<void> rememberMembership(String actorId, String organizationId) async {
    final db = await database;
    await db.insert(
      'workshop_membership_cache',
      {
        'actor_id': actorId,
        'organization_id': organizationId,
        'validated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> cachedOrganizationId(String actorId) async {
    final db = await database;
    final rows = await db.query(
      'workshop_membership_cache',
      columns: ['organization_id'],
      where: 'actor_id=?',
      whereArgs: [actorId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['organization_id'] as String;
  }

  Future<void> stage(PendingWorkflowCommand command) async {
    final db = await database;
    await db.transaction((txn) async {
      final old = await txn.query('workflow_outbox',
          where: 'id=?', whereArgs: [command.id], limit: 1);
      final encoded = jsonEncode(command.fields);
      if (old.isNotEmpty) {
        final existing = old.first;
        if (existing['actor_id'] != command.actorId ||
            existing['organization_id'] != command.organizationId ||
            existing['action'] != command.action ||
            existing['payload_json'] != encoded) {
          throw StateError('Operation ID is already associated with another command.');
        }
        return;
      }
      await txn.insert('workflow_outbox', {
        'id': command.id,
        'actor_id': command.actorId,
        'organization_id': command.organizationId,
        'action': command.action,
        'payload_json': encoded,
        'created_at': command.createdAt,
      });
    }, exclusive: true);
  }

  Future<List<PendingWorkflowCommand>> pendingFor(String actorId) async {
    final db = await database;
    final rows = await db.query(
      'workflow_outbox',
      where: 'actor_id=?',
      whereArgs: [actorId],
      orderBy: 'created_at ASC',
    );
    return rows.map(PendingWorkflowCommand.fromRow).toList(growable: false);
  }

  Future<void> acknowledge(String id, String actorId) async {
    final db = await database;
    await db.delete('workflow_outbox',
        where: 'id=? AND actor_id=?', whereArgs: [id,actorId]);
  }

  Future<int> pendingCount(String actorId) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM workflow_outbox WHERE actor_id=?', [actorId],
    );
    return (rows.first['n'] as int?) ?? 0;
  }
}
