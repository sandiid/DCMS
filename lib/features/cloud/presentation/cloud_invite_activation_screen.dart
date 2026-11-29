import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/cloud/cloud_runtime.dart';

/// Accepts an invitation via a one-time email code. This deliberately avoids
/// Android deep-link setup during the first mobile pilot.
class CloudInviteActivationScreen extends StatefulWidget {
  const CloudInviteActivationScreen({super.key});

  @override
  State<CloudInviteActivationScreen> createState() => _CloudInviteActivationScreenState();
}

class _CloudInviteActivationScreenState extends State<CloudInviteActivationScreen> {
  final email = TextEditingController();
  final code = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false;
  bool showPassword = false;
  String? errorMessage;
  String? verifiedEmailForPasswordSetup;

  @override
  void dispose() {
    email.dispose();
    code.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> acceptInvitation() async {
    final client = CloudRuntime.client;
    if (client == null || busy) return;

    final address = email.text.trim();
    final otp = code.text.trim();
    final newPassword = password.text;
    if (!address.contains('@') || !RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => errorMessage = 'Masukkan email dan kode undangan 6 digit.');
      return;
    }
    if (newPassword.length < 10 || newPassword != confirm.text) {
      setState(() => errorMessage = 'Password minimal 10 karakter dan harus sama.');
      return;
    }
    setState(() {
      busy = true;
      errorMessage = null;
    });
    try {
      // OTP is one-use. If updating the password fails due to network, allow
      // a retry only within this widget after a previously verified invite.
      final alreadyVerified = verifiedEmailForPasswordSetup == address.toLowerCase() &&
          client.auth.currentUser?.email?.toLowerCase() == address.toLowerCase() &&
          client.auth.currentSession != null;
      if (!alreadyVerified) {
        // Invite email template must include {{ .Token }}.
        final verified = await client.auth.verifyOTP(
          type: OtpType.invite,
          email: address,
          token: otp,
        );
        if (verified.user == null || verified.session == null ||
            verified.user!.email?.toLowerCase() != address.toLowerCase()) {
          throw StateError('Kode undangan tidak sesuai dengan akun email.');
        }
        verifiedEmailForPasswordSetup = address.toLowerCase();
      }
      // The newly authenticated recipient, never the inviting Admin, sets
      // their personal secret. No password is sent through the Edge Function.
      await client.auth.updateUser(UserAttributes(password: newPassword));
      verifiedEmailForPasswordSetup = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Akun berhasil diaktifkan. Login cloud siap digunakan.'),
      ));
      context.go('/cloud');
    } catch (e) {
      if (!mounted) return;
      setState(() => errorMessage = 'Aktivasi gagal: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Aktivasi Operator'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.go('/cloud'),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'Masukkan email undangan, kode OTP dari email, lalu buat '
              'password akun sendiri. Kode hanya tersedia jika Admin '
              'sudah mengatur template Invite user di Supabase.',
            ),
            const SizedBox(height: 14),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                labelText: 'Email undangan',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: 'Kode undangan 6 digit',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: !showPassword,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: 'Password baru (minimal 10 karakter)',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: showPassword ? 'Sembunyikan' : 'Tampilkan',
                  icon: Icon(showPassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => showPassword = !showPassword),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirm,
              obscureText: !showPassword,
              decoration: const InputDecoration(
                labelText: 'Konfirmasi password',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => acceptInvitation(),
            ),
            if (errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: busy || CloudRuntime.client == null ? null : acceptInvitation,
              child: const Text('Aktifkan akun'),
            ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      );
}
