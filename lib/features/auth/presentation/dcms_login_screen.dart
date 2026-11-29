import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/dcms_theme.dart';
import '../../../core/cloud/cloud_runtime.dart';

/// Entry screen for unauthenticated operators; no public self-registration.
class DcmsLoginScreen extends StatefulWidget {
  const DcmsLoginScreen({super.key});

  @override
  State<DcmsLoginScreen> createState() => _DcmsLoginScreenState();
}

class _DcmsLoginScreenState extends State<DcmsLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final client = CloudRuntime.client;
    if (client == null) {
      setState(() => _error = 'Konfigurasi Supabase belum tersedia.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await client.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      if (response.session == null || response.user == null) {
        throw const AuthException('Server belum mengonfirmasi login.');
      }
      _password.clear();
      if (!mounted) return;
      context.go('/');
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() =>
          _error = 'Login gagal. Periksa koneksi internet dan coba lagi. $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 64,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AutofillGroup(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(child: Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              color: DcmsPalette.blue,
                              boxShadow: [
                                BoxShadow(
                                  color: DcmsPalette.blue.withValues(alpha: 0.22),
                                  blurRadius: 32,
                                  spreadRadius: 5,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.bolt_rounded, size: 42, color: Colors.white,
                            ),
                          )),
                          const SizedBox(height: 22),
                          const Text(
                            'DCMS',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 35, fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Charger Workshop Management',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14, color: DcmsPalette.secondary,
                            ),
                          ),
                          const SizedBox(height: 32),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Selamat datang kembali',
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Masuk menggunakan akun operator yang '
                                    'telah diotorisasi perusahaan.',
                                    style: TextStyle(
                                      color: DcmsPalette.secondary,
                                      height: 1.5,
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  TextFormField(
                                    controller: _email,
                                    enabled: !_busy,
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    autofillHints: const [
                                      AutofillHints.username,
                                      AutofillHints.email,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Email operator',
                                      prefixIcon: Icon(Icons.mail_outline),
                                    ),
                                    validator: (v) {
                                      final email = v?.trim() ?? '';
                                      return email.contains('@') &&
                                              email.split('@').last.contains('.')
                                          ? null : 'Masukkan email valid.';
                                    },
                                  ),
                                  const SizedBox(height: 15),
                                  TextFormField(
                                    controller: _password,
                                    enabled: !_busy,
                                    obscureText: !_showPassword,
                                    autofillHints: const [AutofillHints.password],
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _signIn(),
                                    decoration: InputDecoration(
                                      labelText: 'Password',
                                      prefixIcon: const Icon(Icons.lock_outline),
                                      suffixIcon: IconButton(
                                        tooltip: _showPassword
                                            ? 'Sembunyikan password'
                                            : 'Tampilkan password',
                                        icon: Icon(
                                          _showPassword
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        ),
                                        onPressed: () => setState(
                                          () => _showPassword = !_showPassword,
                                        ),
                                      ),
                                    ),
                                    validator: (v) => v == null || v.isEmpty
                                        ? 'Password wajib diisi.' : null,
                                  ),
                                  if (_error != null) ...[
                                    const SizedBox(height: 14),
                                    Text(
                                      _error!,
                                      style: TextStyle(
                                        color: theme.colorScheme.error,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 24),
                                  FilledButton.icon(
                                    onPressed: _busy ? null : _signIn,
                                    icon: _busy
                                        ? const SizedBox(
                                            width: 18, height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(Icons.login_rounded),
                                    label: Text(_busy ? 'Memverifikasi...' : 'Masuk ke Dashboard'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          TextButton.icon(
                            onPressed: _busy ? null :
                                () => context.go('/cloud/activate'),
                            icon: const Icon(Icons.mark_email_read_outlined),
                            label: const Text('Aktivasi akun dari undangan Admin'),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Akses terbatas untuk operator terdaftar. '
                            'Seluruh data workshop dilindungi oleh Supabase Auth.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: DcmsPalette.secondary,
                              fontSize: 11,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Instead of accidentally returning to unauthenticated SQLite mode,
/// a build with no valid cloud configuration displays an actionable error.
class DcmsSetupScreen extends StatelessWidget {
  const DcmsSetupScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.cloud_off_outlined,
                      color: DcmsPalette.amber,
                      size: 44,
                    ),
                    const SizedBox(height: 18),
                    Text('Konfigurasi Cloud Diperlukan',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    const Text(
                      'DCMS sekarang menggunakan login operator Supabase. '
                      'Build ini belum berhasil mengaktifkan koneksi cloud.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    SelectableText(
                      CloudRuntime.startupError ??
                          'Periksa SUPABASE_URL dan SUPABASE_PUBLISHABLE_KEY.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: DcmsPalette.secondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const SelectableText(
                      'flutter run --dart-define-from-file=dcms.local.json',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        color: DcmsPalette.blueLight,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
