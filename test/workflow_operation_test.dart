import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/workflows/data/workshop_workflow_repository.dart';
import 'package:dcms/features/workflows/data/workflow_outbox.dart';

void main() {
  group('Server-idempotent workflow command', () {
    test('creates stable identity without rewriting caller fields', () {
      final mutable = {'quantity': 3, 'compatibility_verified': true};
      final operation = WorkflowOperation(
        id: '11111111-1111-4111-8111-111111111111',
        action: 'transfer',
        fields: mutable,
      );
      mutable['quantity'] = 999;
      expect(operation.fields['quantity'], 3);
      expect(operation.id, '11111111-1111-4111-8111-111111111111');
      expect(() => operation.fields['quantity'] = 9, throwsUnsupportedError);
    });

    test('server retry can reconstruct the same operation from persisted row', () {
      final payload = <String, dynamic>{
        'component_id': 'component-example',
        'from_location_id': 'source-example',
        'to_location_id': 'target-example',
        'quantity': 2,
        'compatibility_verified': true,
        'reason': 'Approved test transfer',
      };
      final persisted = PendingWorkflowCommand.fromRow({
        'id': '11111111-1111-4111-8111-111111111111',
        'actor_id': '22222222-2222-4222-8222-222222222222',
        'organization_id': '33333333-3333-4333-8333-333333333333',
        'action': 'transfer',
        'payload_json': jsonEncode(payload),
        'created_at': '2026-11-29T00:00:00Z',
      });
      final retry = WorkflowOperation(
        id: persisted.id,
        action: persisted.action,
        fields: persisted.fields,
      );
      expect(retry.fields, payload);
      expect(retry.id, persisted.id);
      expect(persisted.actorId, '22222222-2222-4222-8222-222222222222');
    });

    test('different workflow commands generate independent UUIDs', () {
      final a = WorkflowOperation(
        action: 'inspect',
        fields: {'result': 'fail'},
      );
      final b = WorkflowOperation(
        action: 'inspect',
        fields: {'result': 'fail'},
      );
      expect(a.id, isNot(b.id));
    });
  });
}
