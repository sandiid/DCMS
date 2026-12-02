import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/dcms_theme.dart';
import '../../../core/cloud/cloud_runtime.dart';
import '../../chargers/data/charger_repository.dart';
import '../../chargers/data/charger_condition_repository.dart';
import '../../chargers/domain/charger_condition.dart';
import '../../cloud/data/cloud_workshop_repository.dart';

/// Retained because the existing charger, import and migration screens
/// invalidate this provider after writes.
final chargerCountProvider = FutureProvider<int>(
  (ref) => ref.read(chargerRepositoryProvider).count(),
);

class DcmsBrandTotal {
  const DcmsBrandTotal(this.name, this.count);
  final String name;
  final int count;
}

class DcmsDashboardSummary {
  const DcmsDashboardSummary({
    required this.totalChargers,
    required this.openShortages,
    required this.requiredParts,
    required this.brandTotals,
    this.rentalChargers = 0,
  });

  final int totalChargers;
  final int rentalChargers;
  final int openShortages;
  final int requiredParts;
  final List<DcmsBrandTotal> brandTotals;

  int get brandCount => brandTotals.length;

  factory DcmsDashboardSummary.fromRows(
    List<Map<String, Object?>> chargers,
    List<Map<String, Object?>> shortages, {
    int rentalChargers = 0,
  }) {
    final brands = <String, int>{};
    for (final item in chargers) {
      final brand = (item['brand']?.toString() ?? '').trim();
      final name = brand.isEmpty ? 'Tidak diketahui' : brand;
      brands[name] = (brands[name] ?? 0) + 1;
    }
    final sorted = [
      for (final entry in brands.entries)
        DcmsBrandTotal(entry.key, entry.value),
    ]..sort((a, b) {
      final byQuantity = b.count.compareTo(a.count);
      return byQuantity == 0
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : byQuantity;
    });

    var activeCases = 0;
    var required = 0;
    for (final item in shortages) {
      if (item['status'] != 'open' && item['status'] != 'ordered') continue;
      activeCases += 1;
      final quantity = item['required_quantity'];
      if (quantity is num) required += quantity.toInt();
    }
    return DcmsDashboardSummary(
      totalChargers: chargers.length,
      rentalChargers: rentalChargers,
      openShortages: activeCases,
      requiredParts: required,
      brandTotals: List.unmodifiable(sorted),
    );
  }
}

final dcmsDashboardProvider = FutureProvider.autoDispose<DcmsDashboardSummary>(
  (ref) async {
    // A valid cloud configuration is now mandatory for the operational UI.
    const workshop = CloudWorkshopRepository();
    final orgId = await workshop.organizationId();
    final chargers = await workshop.list();
    final shortages = <Map<String, Object?>>[];
    // Explicit pagination: the server's default 1000-row limit must not
    // silently undercount shortages in a large workshop.
    for (var offset = 0; offset < 100000; offset += 500) {
      final batch = await workshop.client
          .from('component_shortages')
          .select('status,required_quantity')
          .eq('organization_id', orgId)
          .range(offset, offset + 499);
      for (final item in batch) {
        shortages.add(Map<String, Object?>.from(item));
      }
      if (batch.length < 500) {
        final conditions = await const ChargerConditionRepository()
            .forChargers(chargers.map((row) => row['id'] as String));
        return DcmsDashboardSummary.fromRows(chargers, shortages,
          rentalChargers: conditions.values.where((condition) =>
              condition == ChargerCondition.rentalCustomer).length,
        );
      }
    }
    throw StateError('Jumlah laporan terlalu besar untuk ditampilkan.');
  },
);

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(dcmsDashboardProvider);
    final user = CloudRuntime.client?.auth.currentUser;
    return Scaffold(
      body: SafeArea(
        top: true,
        bottom: false,
        child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(dcmsDashboardProvider);
          try {
            await ref.read(dcmsDashboardProvider.future);
          } catch (_) {
            // Error will be rendered through the provider below.
          }
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
              children: [
                _WorkshopHeader(
                  email: user?.email ?? 'Operator',
                  onSettings: () => context.go('/account'),
                ),
                const SizedBox(height: 28),
                const _SectionHeading(
                  eyebrow: 'WORKSHOP OVERVIEW',
                  title: 'Ringkasan Operasional',
                ),
                const SizedBox(height: 14),
                summary.when(
                  loading: () => const SizedBox(
                    height: 220,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, stack) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Icon(
                            Icons.cloud_off_outlined,
                            color: DcmsPalette.amber,
                            size: 32,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Statistik workshop belum dapat dimuat',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            '$error',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: DcmsPalette.secondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () => ref.invalidate(dcmsDashboardProvider),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (data) => _StatsGrid(summary: data),
                ),
                const SizedBox(height: 24),
                const _SectionHeading(
                  eyebrow: 'QUICK ACTIONS',
                  title: 'Akses Cepat',
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => context.go('/scan'),
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Scan Charger'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.go('/chargers'),
                        icon: const Icon(Icons.format_list_bulleted),
                        label: const Text('Data Charger'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _ActionTile(
                  icon: Icons.add_circle_outline,
                  title: 'Registrasi Charger',
                  subtitle: 'Tambah aset baru dan buat kode QR unik',
                  onTap: () => context.go('/chargers/new'),
                ),
                const SizedBox(height: 10),
                _ActionTile(
                  icon: Icons.inventory_2_outlined,
                  title: 'Spare Part & Pengadaan',
                  subtitle: 'Stok, kekurangan, transfer, dan pembelian',
                  onTap: () => context.go('/workshop/parts'),
                ),
                const SizedBox(height: 24),
                const _SectionHeading(
                  eyebrow: 'ASSET BREAKDOWN',
                  title: 'Data Berdasarkan Merk',
                ),
                const SizedBox(height: 13),
                summary.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(20),
                    child: LinearProgressIndicator(),
                  ),
                  error: (error, stack) => const Text(
                    'Distribusi merk belum tersedia.',
                    style: TextStyle(color: DcmsPalette.secondary),
                  ),
                  data: (data) => _BrandDistribution(summary: data),
                ),
                const SizedBox(height: 24),
                _ActionTile(
                  icon: Icons.sync_problem_outlined,
                  title: 'Periksa Antrean Operasi',
                  subtitle: 'Lihat perintah yang belum dikonfirmasi server',
                  onTap: () => context.go('/workshop/pending'),
                ),
                const SizedBox(height: 13),
                const Text(
                  'Statistik dihitung dari DCMS Workshop di Supabase. '
                  'Data Pilot dan arsip SQLite lama tidak digabungkan.',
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
    );
  }
}

class _WorkshopHeader extends StatelessWidget {
  const _WorkshopHeader({
    required this.email,
    required this.onSettings,
  });
  final String email;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: DcmsPalette.blue,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.bolt_rounded, size: 30, color: Colors.white),
      ),
      const SizedBox(width: 12),
      Expanded(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Charger Manager',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.35,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Workshop Management System',
            style: TextStyle(
              color: DcmsPalette.secondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DcmsPalette.blueLight,
              fontSize: 11,
            ),
          ),
        ],
      )),
      IconButton.filledTonal(
        tooltip: 'Akun & pengaturan',
        onPressed: onSettings,
        icon: const Icon(Icons.settings_outlined),
      ),
    ],
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.eyebrow,
    required this.title,
  });
  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(eyebrow, style: const TextStyle(
        letterSpacing: 1.5,
        fontWeight: FontWeight.w700,
        fontSize: 10,
        color: DcmsPalette.blueLight,
      )),
      const SizedBox(height: 6),
      Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
      )),
    ],
  );
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.summary});
  final DcmsDashboardSummary summary;

  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 2,
    crossAxisSpacing: 12,
    mainAxisSpacing: 12,
    childAspectRatio: 1.35,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    children: [
      _MetricCard(
        icon: Icons.battery_charging_full,
        value: summary.totalChargers,
        label: 'Total Charger',
        accent: DcmsPalette.blueLight,
      ),
      _MetricCard(
        icon: Icons.report_problem_outlined,
        value: summary.openShortages,
        label: 'Kekurangan Part',
        accent: DcmsPalette.amber,
      ),
      _MetricCard(
        icon: Icons.inventory_2_outlined,
        value: summary.requiredParts,
        label: 'Spare Part Dibutuhkan',
        accent: const Color(0xFFFB923C),
      ),
      _MetricCard(
        icon: Icons.local_shipping_outlined,
        value: summary.rentalChargers,
        label: 'Di Rental Customer',
        accent: Colors.lightBlueAccent,
      ),
      _MetricCard(
        icon: Icons.sell_outlined,
        value: summary.brandCount,
        label: 'Merk Charger',
        accent: DcmsPalette.teal,
      ),
    ],
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
  });
  final IconData icon;
  final int value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: 20, color: accent),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('$value', style: TextStyle(
              color: accent,
              fontWeight: FontWeight.w800,
              fontSize: 29,
            )),
          ),
          Text(label, maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DcmsPalette.text,
              fontSize: 12,
              height: 1.15,
            )),
        ],
      ),
    ),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14, vertical: 4,
      ),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: DcmsPalette.surfaceRaised,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: DcmsPalette.blueLight),
      ),
      title: Text(title, style: const TextStyle(
        fontWeight: FontWeight.w700, fontSize: 14,
      )),
      subtitle: Text(subtitle, style: const TextStyle(
        color: DcmsPalette.secondary, fontSize: 11,
      )),
      trailing: const Icon(
        Icons.chevron_right,
        color: DcmsPalette.secondary,
      ),
    ),
  );
}

class _BrandDistribution extends StatelessWidget {
  const _BrandDistribution({required this.summary});
  final DcmsDashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    if (summary.brandTotals.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            'Belum ada data charger di workshop. '
            'Tambahkan charger atau migrasikan data lokal lama.',
            style: TextStyle(color: DcmsPalette.secondary, height: 1.5),
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            for (final brand in summary.brandTotals.take(8)) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(brand.name.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      )),
                  ),
                  Text('${brand.count} unit',
                    style: const TextStyle(
                      color: DcmsPalette.secondary, fontSize: 12,
                    )),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  // Normalize against the largest brand count so the
                  // leading brand fills the bar, as in the design reference.
                  value: brand.count / summary.brandTotals.first.count,
                  minHeight: 6,
                  backgroundColor: DcmsPalette.surfaceRaised,
                  color: DcmsPalette.blue,
                ),
              ),
              const SizedBox(height: 17),
            ],
            if (summary.brandTotals.length > 8)
              Text(
                '+ ${summary.brandTotals.length - 8} merk lainnya',
                style: const TextStyle(
                  color: DcmsPalette.secondary, fontSize: 12,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
