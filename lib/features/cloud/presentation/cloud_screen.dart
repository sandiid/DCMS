import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cloud/cloud_runtime.dart';
import '../data/cloud_catalog_repository.dart';

/// Transitional cloud area. It authenticates through Supabase Auth and allows
/// read-only inspection of organization-scoped data while the legacy charger
/// workflows still use SQLite. No cloud writes or self-signup are exposed.
class CloudScreen extends StatefulWidget {
  const CloudScreen({super.key});

  @override
  State<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends State<CloudScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  StreamSubscription<AuthState>? authSubscription;

  bool busy = false;
  bool showPassword = false;
  String? errorMessage;
  String? selectedOrganizationId;
  Future<List<CloudMembership>>? membershipsFuture;
  Future<List<CloudCharger>>? chargersFuture;

  SupabaseClient? get client => CloudRuntime.client;
  CloudCatalogRepository? get catalog {
    final c = client;
    return c == null ? null : CloudCatalogRepository(c);
  }

  @override
  void initState() {
    super.initState();
    final c = client;
    if (c != null) {
      authSubscription = c.auth.onAuthStateChange.listen((state) {
        if (!mounted) return;
        // Memberships are always re-read from the protected server after
        // an authentication event. Never trust a user-editable JWT profile.
        setState(() {
          errorMessage = null;
          selectedOrganizationId = null;
          chargersFuture = null;
          membershipsFuture = c.auth.currentUser == null
              ? null
              : CloudCatalogRepository(c).listMemberships();
        });
      }, onError: (Object error) {
        if (!mounted) return;
        setState(() => errorMessage = 'Sesi cloud bermasalah: $error');
      });
      if (c.auth.currentUser != null) {
        membershipsFuture = CloudCatalogRepository(c).listMemberships();
      }
    }
  }

  @override
  void dispose() {
    authSubscription?.cancel();
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  void showError(Object error) {
    if (!mounted) return;
    setState(() => errorMessage = error is AuthException
        ? error.message
        : error.toString());
  }

  Future<void> signIn() async {
    final c = client;
    if (c == null || busy) return;
    final email = emailController.text.trim();
    final password = passwordController.text;
    if (!email.contains('@') || password.isEmpty) {
      setState(() => errorMessage = 'Masukkan email dan password yang valid.');
      return;
    }
    setState(() {
      busy = true;
      errorMessage = null;
    });
    try {
      final result = await c.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (result.user == null || result.session == null) {
        throw const AuthException('Login belum menghasilkan sesi aktif.');
      }
      passwordController.clear();
      if (!mounted) return;
      setState(() {
        membershipsFuture = CloudCatalogRepository(c).listMemberships();
        selectedOrganizationId = null;
        chargersFuture = null;
      });
    } catch (error) {
      showError(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> signOut() async {
    final c = client;
    if (c == null || busy) return;
    setState(() {
      busy = true;
      errorMessage = null;
    });
    try {
      await c.auth.signOut();
      if (!mounted) return;
      setState(() {
        membershipsFuture = null;
        selectedOrganizationId = null;
        chargersFuture = null;
      });
    } catch (error) {
      showError(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void reload() {
    final repository = catalog;
    if (repository == null) return;
    setState(() {
      errorMessage = null;
      if (selectedOrganizationId == null) {
        membershipsFuture = repository.listMemberships();
      } else {
        chargersFuture = repository.listChargers(selectedOrganizationId!);
      }
    });
  }

  void selectOrganization(String? organizationId) {
    final repository = catalog;
    if (repository == null) return;
    setState(() {
      selectedOrganizationId = organizationId;
      chargersFuture = organizationId == null
          ? null
          : repository.listChargers(organizationId);
    });
  }

  Widget loginForm() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Login Supabase',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Gunakan akun yang sudah dibuat dan diberi akses oleh admin. '
                  'Pendaftaran mandiri belum diaktifkan di DCMS.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: emailController,
                  enabled: !busy,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passwordController,
                  enabled: !busy,
                  obscureText: !showPassword,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Password',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: showPassword ? 'Sembunyikan' : 'Tampilkan',
                      icon: Icon(showPassword ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => showPassword = !showPassword),
                    ),
                  ),
                  onSubmitted: (_) => signIn(),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: busy ? null : signIn,
                  icon: const Icon(Icons.login),
                  label: const Text('Masuk ke Supabase'),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: busy ? null : () => context.go('/cloud/activate'),
                  icon: const Icon(Icons.mark_email_read_outlined),
                  label: const Text('Punya kode undangan operator?'),
                ),
              ],
            ),
          ),
        ),
      );

  Widget cloudContent() {
    final c = client!;
    final memberships = membershipsFuture;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Sesi Supabase aktif',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                SelectableText(c.auth.currentUser?.email ?? 'Email tidak tersedia'),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: busy ? null : signOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Keluar dari Cloud'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text('Organisasi yang diizinkan',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (memberships == null)
          const Text('Belum ada data keanggotaan. Muat ulang untuk mengecek.')
        else
          FutureBuilder<List<CloudMembership>>(
            future: memberships,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ));
              }
              if (snapshot.hasError) {
                return Text('Gagal membaca keanggotaan: ${snapshot.error}');
              }
              final members = snapshot.data ?? [];
              if (members.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Login berhasil, tetapi akun ini belum terdaftar sebagai '
                      'anggota organisasi DCMS. Admin perlu memberikan '
                      'keanggotaan dari proses yang terverifikasi. '
                      'Tidak ada data cloud yang dapat dibaca.',
                    ),
                  ),
                );
              }
              final adminForSelectedOrganization = members.any(
                (member) => member.organizationId == selectedOrganizationId &&
                    member.role == 'admin',
              );
              final pilotForSelectedOrganization = members.any(
                (member) => member.organizationId == selectedOrganizationId &&
                    member.organizationName == 'DCMS Pilot',
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                key: ValueKey(selectedOrganizationId),
                value: selectedOrganizationId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Pilih organisasi',
                  border: OutlineInputBorder(),
                ),
                hint: const Text('Pilih organisasi'),
                items: [
                  for (final member in members)
                    DropdownMenuItem(
                      value: member.organizationId,
                      child: Text(
                        '${member.organizationName} • ${member.roleLabel}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: busy ? null : selectOrganization,
                  ),
                  if (adminForSelectedOrganization) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => context.push(
                                '/cloud/operators/$selectedOrganizationId',
                              ),
                      icon: const Icon(Icons.admin_panel_settings_outlined),
                      label: const Text('Kelola Operator Cloud'),
                    ),
                  ],
                  if (pilotForSelectedOrganization) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => context.push(
                                '/cloud/pilot/$selectedOrganizationId/new',
                              ),
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('Registrasi Charger Dummy (Pilot)'),
                    ),
                  ],
                ],
              );
            },
          ),
        const SizedBox(height: 14),
        if (selectedOrganizationId != null) ...[
          Text('Charger Cloud (hanya baca)',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FutureBuilder<List<CloudCharger>>(
            future: chargersFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Text('Gagal memuat inventaris cloud: ${snapshot.error}');
              }
              final chargers = snapshot.data ?? [];
              if (chargers.isEmpty) {
                return const Text(
                  'Belum ada charger di database cloud. '
                  'Data SQLite pada HP belum dimigrasikan.',
                );
              }
              return Column(
                children: [
                  for (final charger in chargers)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.cloud_done_outlined),
                        title: Text(charger.assetCode),
                        subtitle: Text(
                          '${charger.brand} • ${charger.model ?? 'Model belum diisi'}'
                          '\nUUID: ${charger.id}',
                        ),
                        isThreeLine: true,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = client;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Supabase Cloud'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
        actions: [
          IconButton(
            tooltip: 'Muat ulang data',
            onPressed: c?.auth.currentUser == null || busy ? null : reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Mode transisi: fitur inventaris, scan, QR, foto dan backup '
                'di halaman lain tetap menggunakan SQLite. '
                'Data charger cloud dapat dibaca di sini. Registrasi data '
                'dummy hanya tersedia pada organisasi DCMS Pilot. '
                'Tidak ada sinkronisasi dengan SQLite.',
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (c == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Supabase belum aktif untuk build ini',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(CloudRuntime.startupError ?? 'Konfigurasi tidak tersedia.'),
                    const SizedBox(height: 8),
                    const Text(
                      'Tambahkan SUPABASE_PUBLISHABLE_KEY saat menjalankan '
                      'flutter run. Aplikasi lokal tetap bisa dipakai.',
                    ),
                  ],
                ),
              ),
            )
          else if (c.auth.currentSession == null)
            loginForm()
          else
            cloudContent(),
          if (errorMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              errorMessage!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
