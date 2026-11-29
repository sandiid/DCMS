import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../data/cloud_operator_admin_repository.dart';

/// Only accesses operator data through the admin-checked Edge Function.
/// Showing this screen is not a permission boundary: backend checks each call.
class CloudOperatorsScreen extends StatefulWidget {
  const CloudOperatorsScreen({super.key, required this.organizationId});

  final String organizationId;

  @override
  State<CloudOperatorsScreen> createState() => _CloudOperatorsScreenState();
}

class _CloudOperatorsScreenState extends State<CloudOperatorsScreen> {
  Future<List<CloudOperator>>? membersFuture;
  bool busy = false;
  String? feedback;
  String? errorMessage;

  CloudOperatorAdminRepository? get repo {
    final client = CloudRuntime.client;
    return client == null ? null : CloudOperatorAdminRepository(client);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    final repository = repo;
    setState(() {
      membersFuture = repository?.list(widget.organizationId);
    });
  }

  Future<void> perform(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      feedback = null;
      errorMessage = null;
    });
    try {
      await operation();
      if (!mounted) return;
      load();
    } catch (e) {
      if (!mounted) return;
      setState(() => errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> invite() async {
    final repository = repo;
    if (repository == null) return;
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    var role = 'technician';

    try {
      final input = await showDialog<Map<String, String>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Undang operator'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Undangan hanya untuk Teknisi atau Supervisor. '
                    'Penerima harus mengaktifkan akun lewat email.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameController,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Nama operator'),
                    textCapitalization: TextCapitalization.words,
                  ),
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email operator'),
                  ),
                  DropdownButtonFormField<String>(
                    value: role,
                    decoration: const InputDecoration(labelText: 'Role awal'),
                    items: const [
                      DropdownMenuItem(value: 'technician', child: Text('Teknisi')),
                      DropdownMenuItem(value: 'supervisor', child: Text('Supervisor')),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => role = value);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  final name = nameController.text.trim();
                  final email = emailController.text.trim();
                  if (name.length < 2 || !email.contains('@')) return;
                  Navigator.pop(dialogContext, {
                    'name': name,
                    'email': email,
                    'role': role,
                  });
                },
                child: const Text('Lanjut'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || input == null) return;

      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kirim undangan?'),
          content: Text(
            'Kirim undangan ke ${input['email']} sebagai '
            '${input['role'] == 'supervisor' ? 'Supervisor' : 'Teknisi'}? '
            'Jika email sudah terdaftar di Supabase Auth, akun akan '
            'ditambahkan ke organisasi tanpa mengirim email ulang.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Konfirmasi')),
          ],
        ),
      );
      if (!mounted || proceed != true) return;

      await perform(() async {
        final result = await repository.invite(
          organizationId: widget.organizationId,
          displayName: input['name']!,
          email: input['email']!,
          role: input['role']!,
        );
        if (mounted) {
          setState(() => feedback = result.message);
        }
      });
    } finally {
      // Do not dispose while dialog routes are still animating; controllers
      // are no longer used once their routes are closed.
      nameController.dispose();
      emailController.dispose();
    }
  }

  Future<void> changeRole(CloudOperator member) async {
    final repository = repo;
    if (repository == null) return;
    var nextRole = member.role;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Role: ${member.displayName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Perubahan role memengaruhi hak akses cloud.'),
              DropdownButtonFormField<String>(
                value: nextRole,
                items: const [
                  DropdownMenuItem(value: 'technician', child: Text('Teknisi')),
                  DropdownMenuItem(value: 'supervisor', child: Text('Supervisor')),
                  DropdownMenuItem(value: 'admin', child: Text('Admin')),
                ],
                onChanged: (v) {
                  if (v != null) update(() => nextRole = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(
              onPressed: nextRole == member.role
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Ubah role'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true) return;
    await perform(() async {
      await repository.setRole(
        organizationId: widget.organizationId,
        userId: member.userId,
        role: nextRole,
      );
      if (mounted) setState(() => feedback = 'Role ${member.displayName} diperbarui.');
    });
  }

  Future<void> changeActive(CloudOperator member) async {
    final repository = repo;
    if (repository == null) return;
    final nextActive = !member.isActive;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(nextActive ? 'Aktifkan operator?' : 'Nonaktifkan operator?'),
        content: Text(
          '${member.displayName}: perubahan status ini memengaruhi '
          'akses ke data DCMS Workshop. Server akan melindungi Admin terakhir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Konfirmasi')),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    await perform(() async {
      await repository.setActive(
        organizationId: widget.organizationId,
        userId: member.userId,
        isActive: nextActive,
      );
      if (mounted) setState(() => feedback = 'Status ${member.displayName} diperbarui.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentId = CloudRuntime.client?.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Operator Cloud'),
        leading: IconButton(
          onPressed: () => context.go('/cloud'),
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: repo == null
          ? null
          : FloatingActionButton.extended(
              onPressed: busy ? null : invite,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Undang operator'),
            ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Hanya Admin aktif dapat melihat dan mengelola operator cloud. '
                'Fitur ini terpisah dari profil operator lokal SQLite. '
                'Pastikan template email undangan Supabase sudah menggunakan '
                'kode OTP sebelum mengirim undangan pertama.',
              ),
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (feedback != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(feedback!, style: const TextStyle(color: Colors.greenAccent)),
            ),
          if (errorMessage != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(errorMessage!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (repo == null)
            const Text('Supabase belum dikonfigurasi.')
          else if (membersFuture == null)
            const Text('Daftar operator belum dimuat.')
          else
            FutureBuilder<List<CloudOperator>>(
              future: membersFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Text('Tidak dapat memuat operator: ${snapshot.error}');
                }
                final members = snapshot.data ?? const <CloudOperator>[];
                if (members.isEmpty) return const Text('Belum ada operator cloud.');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('${members.length} anggota', style: Theme.of(context).textTheme.titleMedium),
                    ),
                    for (final member in members)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(member.displayName, style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 3),
                              Text(member.email ?? 'Email belum tersedia'),
                              const SizedBox(height: 6),
                              Text(
                                '${member.roleLabel} • ${member.isActive ? 'Aktif' : 'Nonaktif'}'
                                '${member.userId == currentId ? ' (akun saya)' : ''}',
                              ),
                              if (member.userId != currentId)
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    OutlinedButton(
                                      onPressed: busy ? null : () => changeRole(member),
                                      child: const Text('Ubah role'),
                                    ),
                                    TextButton(
                                      onPressed: busy ? null : () => changeActive(member),
                                      child: Text(member.isActive ? 'Nonaktifkan' : 'Aktifkan'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 90),
        ],
      ),
    );
  }
}
