import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/database/local_database.dart';

/// Legacy archive only. Never permits writes or changes the active cloud
/// workshop inventory. Kept until the cloud migration is verified.
class LegacyInventoryScreen extends StatefulWidget {
  const LegacyInventoryScreen({super.key});

  @override
  State<LegacyInventoryScreen> createState() => _LegacyInventoryScreenState();
}

class _LegacyInventoryScreenState extends State<LegacyInventoryScreen> {
  late final Future<List<Map<String, Object?>>> rows;

  @override
  void initState() {
    super.initState();
    rows = _load();
  }

  Future<List<Map<String, Object?>>> _load() async {
    final db = await LocalDatabase.instance.database;
    return db.query('chargers', orderBy: 'asset_code ASC');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Arsip SQLite Lama'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.go('/'),
          ),
        ),
        body: FutureBuilder<List<Map<String, Object?>>>(
          future: rows,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              if (snapshot.hasError) return Center(
                child: Text('Gagal membaca SQLite: ${snapshot.error}'),
              );
              return const Center(child: CircularProgressIndicator());
            }
            final records = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Card(child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'ARSIP READ-ONLY. Ini bukan database operasional cloud. '
                    'Jangan registrasi atau mengubah data di sini. '
                    'Gunakan menu Migrasi untuk memindahkan UUID, label QR, '
                    'audit dan foto ke Supabase.',
                  ),
                )),
                Text('${records.length} charger di arsip lokal'),
                const SizedBox(height: 12),
                for (final item in records)
                  Card(
                    child: ExpansionTile(
                      title: Text(item['asset_code'] as String? ?? '?'),
                      subtitle: Text(
                        '${item['brand'] ?? '?'} • ${item['model'] ?? '-'}'),
                      children: [
                        Text('UUID: ${item['id']}'),
                        Text('Serial: ${item['serial_number'] ?? '-'}'),
                        const SizedBox(height: 8),
                        QrImageView(
                          data: 'dcms:charger:${item['id']}',
                          version: QrVersions.auto,
                          size: 180,
                          backgroundColor: Colors.white,
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      );
}
