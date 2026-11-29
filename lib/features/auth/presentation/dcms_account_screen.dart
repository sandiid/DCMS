import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/dcms_theme.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';

/// Account tab for current Supabase identity. Roles are always loaded from
/// the protected organization_members table, never from user_metadata.
class DcmsAccountScreen extends StatefulWidget {
  const DcmsAccountScreen({super.key});

  @override
  State<DcmsAccountScreen> createState() => _DcmsAccountScreenState();
}

class _DcmsAccountScreenState extends State<DcmsAccountScreen> {
  bool _busy = false;
  String? _error;
  late Future<String> _membership;

  @override
  void initState() {
    super.initState();
    _membership = _role();
  }

  Future<String> _role() async {
    const cloud = CloudWorkshopRepository();
    final client = cloud.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) return 'Belum login';
    final orgId = await cloud.organizationId();
    final row = await client.from('organization_members')
        .select('role')
        .eq('organization_id', orgId)
        .eq('user_id', userId)
        .eq('is_active', true)
        .maybeSingle();
    return switch (row?['role']) {
      'admin' => 'Administrator',
      'supervisor' => 'Supervisor',
      'technician' => 'Teknisi',
      _ => 'Belum diberikan akses',
    };
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari DCMS?'),
        content: const Text(
          'Sesi Supabase pada perangkat akan diakhiri. '
          'Operasi workflow yang belum terkirim tetap berada di antrean '
          'dan hanya dapat diakses kembali oleh akun yang sama.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await CloudRuntime.client?.auth.signOut();
      if (mounted) context.go('/login');
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal keluar: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget option(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String path,
  }) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      leading: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: DcmsPalette.surfaceRaised,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: DcmsPalette.blueLight),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: DcmsPalette.secondary),
      onTap: () => context.go(path),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final user = CloudRuntime.client?.auth.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Akun & Pengaturan')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 29,
                        backgroundColor: DcmsPalette.blue.withValues(alpha: 0.2),
                        child: const Icon(
                          Icons.person, color: DcmsPalette.blueLight, size: 30,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Operator DCMS', style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700,
                          )),
                          const SizedBox(height: 4),
                          Text(user?.email ?? 'Tidak ada sesi',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: DcmsPalette.secondary,
                            )),
                          const SizedBox(height: 6),
                          FutureBuilder<String>(
                            future: _membership,
                            builder: (ctx, snapshot) {
                              if (snapshot.hasError) {
                                return const Text(
                                  'Akses DCMS Workshop belum tersedia',
                                  style: TextStyle(color: DcmsPalette.amber),
                                );
                              }
                              return Text(
                                snapshot.data ?? 'Memeriksa peran...',
                                style: const TextStyle(
                                  color: DcmsPalette.teal,
                                  fontWeight: FontWeight.w600,
                                ),
                              );
                            },
                          ),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text('PENGELOLAAN', style: Theme.of(context).textTheme.labelMedium?.copyWith(
                letterSpacing: 1.3, color: DcmsPalette.secondary,
              )),
              const SizedBox(height: 12),
              option(context,
                icon: Icons.admin_panel_settings_outlined,
                title: 'Cloud & Operator',
                subtitle: 'Keanggotaan organisasi dan administrasi operator',
                path: '/cloud',
              ),
              const SizedBox(height: 9),
              option(context,
                icon: Icons.sync_problem_outlined,
                title: 'Antrean Operasi',
                subtitle: 'Periksa perubahan yang belum dikonfirmasi server',
                path: '/workshop/pending',
              ),
              const SizedBox(height: 9),
              option(context,
                icon: Icons.cloud_upload_outlined,
                title: 'Migrasi SQLite Lama',
                subtitle: 'Pindahkan inventaris lama tanpa menghapus sumber',
                path: '/legacy/migrate',
              ),
              const SizedBox(height: 9),
              option(context,
                icon: Icons.inventory_2_outlined,
                title: 'Arsip Charger Lokal',
                subtitle: 'Lihat data SQLite lama dalam mode baca-saja',
                path: '/legacy/inventory',
              ),
              const SizedBox(height: 9),
              option(context,
                icon: Icons.backup_outlined,
                title: 'Backup ZIP Lama',
                subtitle: 'Arsip lokal, bukan backup database Supabase',
                path: '/backup',
              ),
              const SizedBox(height: 25),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _logout,
                icon: const Icon(Icons.logout),
                label: Text(_busy ? 'Mengakhiri sesi...' : 'Keluar dari Akun'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Akses data ditentukan oleh keanggotaan aktif dan hak akses '
                'server DCMS Workshop. Data lokal lama tetap disimpan '
                'sampai migrasi dinyatakan berhasil.',
                style: TextStyle(
                  fontSize: 11, color: DcmsPalette.secondary, height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
