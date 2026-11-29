import 'package:flutter_test/flutter_test.dart';

import 'package:dcms/features/cloud/data/cloud_operator_admin_repository.dart';

void main() {
  group('Operator cloud read model', () {
    test('maps server controlled role and activity', () {
      final operator = CloudOperator.fromJson({
        'user_id': '11111111-1111-4111-8111-111111111111',
        'display_name': 'Teknisi Demo',
        'email': 'demo@example.invalid',
        'role': 'technician',
        'is_active': true,
      });
      expect(operator.displayName, 'Teknisi Demo');
      expect(operator.roleLabel, 'Teknisi');
      expect(operator.isActive, isTrue);
    });

    test('admin and supervisor labels are server-derived', () {
      final admin = CloudOperator.fromJson({
        'user_id': '11111111-1111-4111-8111-111111111111',
        'display_name': 'Admin Demo',
        'email': null,
        'role': 'admin',
        'is_active': true,
      });
      final supervisor = CloudOperator.fromJson({
        'user_id': '22222222-2222-4222-8222-222222222222',
        'display_name': 'Supervisor',
        'email': null,
        'role': 'supervisor',
        'is_active': false,
      });
      expect(admin.roleLabel, 'Admin');
      expect(supervisor.roleLabel, 'Supervisor');
      expect(supervisor.isActive, isFalse);
    });

    test('invitation result distinguishes new invite from existing member', () {
      const newInvite = CloudInviteResult(
        invitationSent: true,
        message: 'Undangan terkirim.',
      );
      const existingAccount = CloudInviteResult(
        invitationSent: false,
        message: 'Akun yang sudah ada ditambahkan.',
      );
      expect(newInvite.invitationSent, isTrue);
      expect(existingAccount.invitationSent, isFalse);
    });
  });
}
