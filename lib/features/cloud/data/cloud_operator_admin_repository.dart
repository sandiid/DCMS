import 'package:supabase_flutter/supabase_flutter.dart';

/// Admin-only operations; no privilege is delegated to Flutter. The Edge
/// Function verifies the caller with Supabase Auth and queries membership
/// afresh before using server-owned credentials.
class CloudOperatorAdminRepository {
  const CloudOperatorAdminRepository(this.client);

  final SupabaseClient client;

  Future<Map<String, dynamic>> _invoke(
    String organizationId,
    String action, [
    Map<String, dynamic> extra = const {},
  ]) async {
    if (client.auth.currentSession == null) {
      throw StateError('Login Supabase terlebih dahulu.');
    }
    final result = await client.functions.invoke(
      'manage-operators',
      body: <String, dynamic>{
        'organization_id': organizationId,
        'action': action,
        ...extra,
      },
    );
    final data = result.data;
    if (data is! Map) {
      throw StateError('Respons server operator tidak valid.');
    }
    final response = Map<String, dynamic>.from(data);
    if (result.status < 200 || result.status >= 300) {
      throw StateError(response['error']?.toString() ?? 'Server menolak permintaan.');
    }
    if (response['error'] != null) {
      throw StateError(response['error'].toString());
    }
    return response;
  }

  Future<List<CloudOperator>> list(String organizationId) async {
    final result = await _invoke(organizationId, 'list');
    final data = result['members'];
    if (data is! List) throw StateError('Daftar operator tidak valid.');
    return data.map((e) {
      if (e is! Map) throw const FormatException('Baris operator tidak valid.');
      return CloudOperator.fromJson(Map<String, dynamic>.from(e));
    }).toList(growable: false);
  }

  Future<CloudInviteResult> invite({
    required String organizationId,
    required String displayName,
    required String email,
    required String role,
  }) async {
    final result = await _invoke(organizationId, 'invite', {
      'display_name': displayName.trim(),
      'email': email.trim(),
      'role': role,
    });
    return CloudInviteResult(
      invitationSent: result['invitation_sent'] == true,
      message: result['message']?.toString() ?? 'Operator berhasil ditambahkan.',
    );
  }

  Future<void> setRole({
    required String organizationId,
    required String userId,
    required String role,
  }) async {
    await _invoke(organizationId, 'set_role', {'user_id': userId, 'role': role});
  }

  Future<void> setActive({
    required String organizationId,
    required String userId,
    required bool isActive,
  }) async {
    await _invoke(organizationId, 'set_active', {
      'user_id': userId,
      'is_active': isActive,
    });
  }
}

class CloudInviteResult {
  const CloudInviteResult({required this.invitationSent, required this.message});
  final bool invitationSent;
  final String message;
}

class CloudOperator {
  const CloudOperator({
    required this.userId,
    required this.displayName,
    required this.email,
    required this.role,
    required this.isActive,
  });

  final String userId;
  final String displayName;
  final String? email;
  final String role;
  final bool isActive;

  String get roleLabel => switch (role) {
        'admin' => 'Admin',
        'supervisor' => 'Supervisor',
        'technician' => 'Teknisi',
        _ => role,
      };

  factory CloudOperator.fromJson(Map<String, dynamic> row) => CloudOperator(
        userId: row['user_id'] as String,
        displayName: row['display_name'] as String,
        email: row['email'] as String?,
        role: row['role'] as String,
        isActive: row['is_active'] as bool,
      );
}
