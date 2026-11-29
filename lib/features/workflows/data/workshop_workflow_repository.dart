import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../cloud/data/cloud_workshop_repository.dart';
import 'workflow_outbox.dart';

/// One immutable write intent. Retry must preserve its UUID and payload even
/// if the original HTTP response was lost after PostgreSQL committed.
class WorkflowOperation {
  WorkflowOperation({
    required this.action,
    required Map<String, dynamic> fields,
    String? id,
  }) : id = id ?? const Uuid().v4(),
       fields = Map<String, dynamic>.unmodifiable(
         jsonDecode(jsonEncode(fields)) as Map<String, dynamic>,
       );

  final String id;
  final String action;
  final Map<String, dynamic> fields;
}

class WorkshopWorkflowRepository {
  const WorkshopWorkflowRepository();

  Future<Map<String, dynamic>> execute(WorkflowOperation operation) async {
    const cloud = CloudWorkshopRepository();
    final client = cloud.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) throw StateError('Login Supabase diperlukan.');
    final outbox = WorkflowOutbox.instance;
    String orgId;
    try {
      orgId = await cloud.organizationId();
      await outbox.rememberMembership(userId, orgId);
    } catch (_) {
      final cached = await outbox.cachedOrganizationId(userId);
      if (cached == null) {
        throw StateError(
          'Akses workshop belum pernah diverifikasi online di HP ini. '
          'Sambungkan internet dan login dahulu.',
        );
      }
      orgId = cached;
      // Cached membership is only a hint for offline QUEUING. The server
      // re-verifies current membership and role at actual replay time.
    }
    await outbox.stage(PendingWorkflowCommand(
      id: operation.id,
      actorId: userId,
      organizationId: orgId,
      action: operation.action,
      fields: operation.fields,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    ));
    final result = await client.functions.invoke(
      'workshop-workflows',
      body: {
        'organization_id': orgId,
        'operation_id': operation.id,
        'action': operation.action,
        'fields': operation.fields,
      },
    );
    if (result.data is! Map) {
      throw StateError('Respons workflow DCMS tidak valid.');
    }
    final data = Map<String, dynamic>.from(result.data as Map);
    if (result.status < 200 || result.status >= 300 || data['error'] != null) {
      throw StateError(data['error']?.toString() ??
          'Server DCMS menolak perubahan workflow.');
    }
    await outbox.acknowledge(operation.id, userId);
    return data;
  }

  Future<List<PendingWorkflowCommand>> pendingOperations() async {
    final userId = const CloudWorkshopRepository().client.auth.currentUser?.id;
    if (userId == null) throw StateError('Login Supabase diperlukan.');
    return WorkflowOutbox.instance.pendingFor(userId);
  }

  Future<Map<String, dynamic>> retryPending(PendingWorkflowCommand pending) async {
    final userId = const CloudWorkshopRepository().client.auth.currentUser?.id;
    if (userId == null || userId != pending.actorId) {
      throw StateError('Perintah ini milik akun lain; tidak boleh dikirim.');
    }
    return execute(WorkflowOperation(
      id: pending.id,
      action: pending.action,
      fields: pending.fields,
    ));
  }

  Future<void> cancelPending(PendingWorkflowCommand pending) async {
    final userId = const CloudWorkshopRepository().client.auth.currentUser?.id;
    if (userId == null || userId != pending.actorId) {
      throw StateError('Perintah ini milik akun lain.');
    }
    await WorkflowOutbox.instance.acknowledge(pending.id, userId);
  }

  Future<List<Map<String, dynamic>>> _list(String table, {
    String? chargerId,
    String? order,
    int maxRows = 200,
  }) async {
    const cloud = CloudWorkshopRepository();
    final orgId = await cloud.organizationId();
    var query = cloud.client.from(table)
        .select('*').eq('organization_id', orgId);
    if (chargerId != null) {
      query = query.eq('charger_id', chargerId);
    }
    return query.order(order ?? 'created_at', ascending: false)
        .limit(maxRows);
  }

  Future<Map<String, dynamic>> chargerOverview(String chargerId) async {
    const cloud = CloudWorkshopRepository();
    final orgId = await cloud.organizationId();
    final inspections = await cloud.client
        .from('charger_inspections')
        .select('*')
        .eq('organization_id', orgId)
        .eq('charger_id', chargerId)
        .order('inspected_at', ascending: false)
        .limit(100);
    final readiness = await cloud.client
        .from('charger_readiness')
        .select('*')
        .eq('organization_id', orgId)
        .eq('charger_id', chargerId)
        .maybeSingle();
    final repairs = await cloud.client
        .from('charger_repairs')
        .select('*')
        .eq('organization_id', orgId)
        .eq('charger_id', chargerId)
        .order('opened_at', ascending: false)
        .limit(100);
    final shortages = await cloud.client
        .from('component_shortages')
        .select('*')
        .eq('organization_id', orgId)
        .eq('charger_id', chargerId)
        .order('created_at', ascending: false)
        .limit(100);
    return {
      'inspections': inspections,
      'readiness': readiness,
      'repairs': repairs,
      'shortages': shortages,
    };
  }

  Future<List<Map<String, dynamic>>> components() =>
      _list('components', order: 'created_at', maxRows: 1000);

  Future<List<Map<String, dynamic>>> stock() =>
      _list('component_stock', order: 'updated_at', maxRows: 1000);

  Future<List<Map<String, dynamic>>> transfers() =>
      _list('component_transfers', order: 'occurred_at', maxRows: 200);

  Future<List<Map<String, dynamic>>> purchases() =>
      _list('purchase_requests', order: 'created_at', maxRows: 200);

  Future<List<Map<String, dynamic>>> allShortages() =>
      _list('component_shortages', order: 'created_at', maxRows: 200);

  Future<List<Map<String, dynamic>>> locations() =>
      const CloudWorkshopRepository().catalogs('locations');
}
