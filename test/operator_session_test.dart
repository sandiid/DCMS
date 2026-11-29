import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/operators/data/operator_repository.dart';

class FakeOperators extends OperatorRepository {
  FakeOperators(this.known);

  final Map<String, LocalOperator> known;

  @override
  Future<LocalOperator?> byId(String id) async => known[id];
}

void main() {
  const technician = LocalOperator(
    id: 'demo-operator',
    name: 'Teknisi Demo',
    role: 'technician',
    active: true,
  );
  const inactive = LocalOperator(
    id: 'inactive-operator',
    name: 'Demo Nonaktif',
    role: 'supervisor',
    active: false,
  );

  test('No operator selection rejects data changes', () async {
    final session = OperatorSession(
      repository: FakeOperators({'demo-operator': technician}),
      selectedId: () => null,
    );
    await expectLater(session.requireId(), throwsStateError);
  });

  test('Existing active operator is accepted', () async {
    final session = OperatorSession(
      repository: FakeOperators({'demo-operator': technician}),
      selectedId: () => technician.id,
    );
    expect(await session.requireId(), technician.id);
    expect(technician.roleLabel, 'Teknisi');
  });

  test('Missing or inactive operator cannot attribute an event', () async {
    final repository = FakeOperators({'inactive-operator': inactive});
    for (final id in ['missing', inactive.id]) {
      final session = OperatorSession(repository: repository, selectedId: () => id);
      await expectLater(session.requireId(), throwsStateError);
    }
  });
}
