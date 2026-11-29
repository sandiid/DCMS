import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/cloud/cloud_runtime.dart';
import '../../cloud/data/cloud_workshop_repository.dart';
import '../data/workshop_workflow_repository.dart';

class PartsOverview {
  const PartsOverview({
    required this.parts, required this.stock, required this.locations,
    required this.transfers, required this.purchases, required this.shortages,
    required this.owners,
  });
  final List<Map<String, dynamic>> parts;
  final List<Map<String, dynamic>> stock;
  final List<Map<String, dynamic>> locations;
  final List<Map<String, dynamic>> transfers;
  final List<Map<String, dynamic>> purchases;
  final List<Map<String, dynamic>> shortages;
  final List<Map<String, dynamic>> owners;
}

class WorkshopPartsScreen extends StatefulWidget {
  const WorkshopPartsScreen({super.key});

  @override
  State<WorkshopPartsScreen> createState() => _WorkshopPartsScreenState();
}

class _WorkshopPartsScreenState extends State<WorkshopPartsScreen> {
  static const repository = WorkshopWorkflowRepository();
  late Future<PartsOverview> overview;
  WorkflowOperation? pending;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    overview = load();
  }

  void refresh() {
    if (!mounted) return;
    final nextOverview = load();
    setState(() {
      overview = nextOverview;
    });
  }

  Future<PartsOverview> load() async {
    final parts = await repository.components();
    final stock = await repository.stock();
    final locations = await repository.locations();
    final transfers = await repository.transfers();
    final purchases = await repository.purchases();
    final shortages = await repository.allShortages();
    final owners = await const CloudWorkshopRepository().catalogs('owners');
    return PartsOverview(
      parts: parts, stock: stock, locations: locations, transfers: transfers,
      purchases: purchases, shortages: shortages, owners: owners,
    );
  }

  void inform(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Future<void> submit(String action, Map<String, dynamic> fields) async {
    if (pending != null) {
      inform('Selesaikan operasi tertunda terlebih dahulu.');
      return;
    }
    pending = WorkflowOperation(action: action, fields: fields);
    await retry();
  }

  Future<void> retry() async {
    if (busy || pending == null) return;
    final operation = pending!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await repository.execute(operation);
      pending = null;
      if (!mounted) return;
      inform('Perubahan sudah dicatat di Supabase.');
      refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => error =
          '$e. Jika koneksi terputus, ulangi operasi dengan ID yang sama '
          'untuk mencegah perpindahan atau penerimaan stok ganda.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan operasi?'),
        content: const Text(
          'Permintaan mungkin telah diproses server walaupun respons hilang. '
          'Membuang ID operasi berisiko duplikasi stok. '
          'Periksa stok dan riwayat sebelum membuat perintah baru.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Jangan')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Batalkan')),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() {
      pending = null;
      error = null;
    });
    refresh();
  }

  Future<void> createPart(PartsOverview data) async {
    var partNo = '';
    var partName = '';
    var category = 'other';
    var specs = '';
    String? ownerId;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, change) => AlertDialog(
        title: const Text('Tambah Katalog Komponen'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(onChanged: (v) => partNo = v,
                  decoration: const InputDecoration(labelText: 'Part Number *')),
              TextField(onChanged: (v) => partName = v,
                  decoration: const InputDecoration(labelText: 'Nama komponen *')),
              TextField(onChanged: (v) => category = v,
                  decoration: const InputDecoration(labelText: 'Kategori')),
              TextField(onChanged: (v) => specs = v, maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Spesifikasi / kompatibilitas')),
              DropdownButtonFormField<String>(
                value: ownerId ?? '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Pemilik komponen'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Tidak ditentukan')),
                  for (final o in data.owners)
                    DropdownMenuItem(value: o['id'] as String,
                        child: Text(o['name'] as String, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => change(() => ownerId = v == null || v.isEmpty ? null : v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (partNo.trim().isEmpty || partName.trim().length < 2) return;
              Navigator.pop(ctx, {
                'part_number': partNo.trim(),
                'name': partName.trim(),
                'category': category.trim().isEmpty ? 'other' : category.trim(),
                'owner_id': ownerId,
                'notes': specs.trim(),
              });
            },
            child: const Text('Tambah'),
          ),
        ],
      )),
    );
    if (!mounted || payload == null) return;
    await submit('component_add', payload);
  }

  Future<void> receiveStock(PartsOverview data) async {
    String? partId = data.parts.isEmpty ? null : data.parts.first['id'] as String;
    String? locationId = data.locations.isEmpty ? null : data.locations.first['id'] as String;
    var quantity = '';
    var notes = '';
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, change) => AlertDialog(
        title: const Text('Catat Penerimaan Stok'),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Khusus Supervisor/Admin. Wajib mencantumkan asal stok.'),
            DropdownButtonFormField<String>(
              value: partId,
              decoration: const InputDecoration(labelText: 'Komponen'),
              isExpanded: true,
              items: [
                for (final part in data.parts)
                  DropdownMenuItem(value: part['id'] as String,
                    child: Text('${part['part_number']} — ${part['name']}',
                      overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => change(() => partId = v),
            ),
            DropdownButtonFormField<String>(
              value: locationId,
              decoration: const InputDecoration(labelText: 'Lokasi stok'),
              items: [
                for (final location in data.locations)
                  DropdownMenuItem(value: location['id'] as String,
                    child: Text(location['name'] as String)),
              ],
              onChanged: (v) => change(() => locationId = v),
            ),
            TextField(onChanged: (v) => quantity = v,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah diterima')),
            TextField(onChanged: (v) => notes = v,
                decoration: const InputDecoration(labelText: 'Supplier / referensi penerimaan')),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(quantity);
              if (partId == null || locationId == null || n == null || n<1 ||
                  notes.trim().length<3) return;
              Navigator.pop(ctx, {
                'component_id': partId,
                'location_id': locationId,
                'quantity': n,
                'notes': notes.trim(),
              });
            }, child: const Text('Terima stok'),
          ),
        ],
      )),
    );
    if (!mounted || payload == null) return;
    await submit('stock_receive', payload);
  }

  Future<void> transferStock(PartsOverview data) async {
    String? partId = data.parts.isEmpty ? null : data.parts.first['id'] as String;
    String? sourceId = data.locations.isEmpty ? null : data.locations.first['id'] as String;
    String? destinationId = data.locations.length > 1 ? data.locations[1]['id'] as String : null;
    var quantity = '';
    var reason = '';
    var compatibility = false;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, change) => AlertDialog(
        title: const Text('Transfer Komponen'),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Supervisor/Admin wajib memastikan kompatibilitas '
                'dan kepemilikan sebelum memindahkan stok.'),
            DropdownButtonFormField<String>(
              value: partId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Komponen'),
              items: [
                for (final part in data.parts)
                  DropdownMenuItem(value: part['id'] as String,
                    child: Text('${part['part_number']} — ${part['name']}',
                      overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => change(() => partId = v),
            ),
            DropdownButtonFormField<String>(
              value: sourceId,
              decoration: const InputDecoration(labelText: 'Dari lokasi'),
              items: [
                for (final location in data.locations)
                  DropdownMenuItem(value: location['id'] as String,
                    child: Text(location['name'] as String)),
              ],
              onChanged: (v) => change(() => sourceId = v),
            ),
            DropdownButtonFormField<String>(
              value: destinationId,
              decoration: const InputDecoration(labelText: 'Ke lokasi'),
              items: [
                for (final location in data.locations)
                  DropdownMenuItem(value: location['id'] as String,
                    child: Text(location['name'] as String)),
              ],
              onChanged: (v) => change(() => destinationId = v),
            ),
            TextField(onChanged: (v) => quantity = v,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah dipindahkan')),
            TextField(onChanged: (v) => reason = v, maxLines: 2,
                decoration: const InputDecoration(labelText: 'Alasan / bukti otorisasi')),
            CheckboxListTile(
              value: compatibility,
              contentPadding: EdgeInsets.zero,
              title: const Text('Kompatibilitas telah diperiksa secara teknis'),
              onChanged: (v) => change(() => compatibility = v ?? false),
            ),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(quantity);
              if (partId == null || sourceId == null || destinationId == null ||
                  sourceId == destinationId || !compatibility || n == null ||
                  n<1 || reason.trim().length<3) return;
              Navigator.pop(ctx, {
                'component_id': partId,
                'from_location_id': sourceId,
                'to_location_id': destinationId,
                'quantity': n,
                'reason': reason.trim(),
                'compatibility_verified': compatibility,
              });
            },
            child: const Text('Setujui transfer'),
          ),
        ],
      )),
    );
    if (!mounted || payload == null) return;
    await submit('transfer', payload);
  }

  Future<void> purchase(PartsOverview data) async {
    String? partId = data.parts.isEmpty ? null : data.parts.first['id'] as String;
    String? locationId = data.locations.isEmpty ? null : data.locations.first['id'] as String;
    var quantity = '';
    var notes = '';
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, change) => AlertDialog(
        title: const Text('Ajukan Pengadaan Komponen'),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: partId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Komponen'),
              items: [
                for (final part in data.parts)
                  DropdownMenuItem(value: part['id'] as String,
                    child: Text('${part['part_number']} — ${part['name']}',
                      overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => change(() => partId = v),
            ),
            DropdownButtonFormField<String>(
              value: locationId,
              decoration: const InputDecoration(labelText: 'Lokasi tujuan stok'),
              items: [
                for (final location in data.locations)
                  DropdownMenuItem(value: location['id'] as String,
                    child: Text(location['name'] as String)),
              ],
              onChanged: (v) => change(() => locationId = v),
            ),
            TextField(onChanged: (v) => quantity = v,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah diminta')),
            TextField(onChanged: (v) => notes = v,
                decoration: const InputDecoration(labelText: 'Justifikasi pengadaan')),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(quantity);
              if (partId == null || locationId == null || n == null || n<1) return;
              Navigator.pop(ctx, {
                'component_id': partId,
                'target_location_id': locationId,
                'quantity': n,
                'notes': notes.trim(),
              });
            }, child: const Text('Ajukan'),
          ),
        ],
      )),
    );
    if (!mounted || payload == null) return;
    await submit('purchase_request', payload);
  }

  Future<void> purchaseStatus(Map<String, dynamic> item) async {
    final current = item['status'];
    final options = switch(current) {
      'requested' => const ['approved','cancelled'],
      'approved' => const ['ordered','cancelled'],
      'ordered' => const ['received','cancelled'],
      _ => const <String>[],
    };
    if (options.isEmpty) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Ubah Status Pengadaan'),
        children: [
          for (final status in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, status),
              child: Text(switch (status) {
                'approved' => 'Setujui',
                'ordered' => 'Sudah dipesan',
                'received' => 'Sudah diterima (tambah stok)',
                _ => 'Batalkan',
              }),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    await submit('purchase_status', {
      'purchase_id': item['id'],
      'status': choice,
    });
  }

  String partLabel(String? id, PartsOverview overview) {
    for (final part in overview.parts) {
      if (part['id'] == id) return '${part['part_number']} • ${part['name']}';
    }
    return id ?? '-';
  }

  String locationLabel(String? id, PartsOverview overview) {
    for (final location in overview.locations) {
      if (location['id'] == id) return location['name'] as String;
    }
    return id ?? '-';
  }

  Widget heading(String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(value, style: Theme.of(context).textTheme.titleLarge),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Komponen & Pengadaan'),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.go('/'),
      ),
      actions: [
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Card(child: Padding(
          padding: EdgeInsets.all(14),
          child: Text('Stok dicatat per lokasi. Transfer harus disetujui '
            'Supervisor/Admin dan jumlah asal harus cukup. '
            'Penerimaan pengadaan hanya menambah stok sekali.'),
        )),
        if (!CloudRuntime.shouldUseCloud)
          const Text('Modul ini memerlukan Supabase Auth.')
        else ...[
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (pending != null) ...[
            Text('Perintah tertunda: ${pending!.action}'),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: busy ? null : retry,
                  child: const Text('Coba ulang')),
              TextButton(onPressed: busy ? null : discard,
                  child: const Text('Batalkan')),
            ]),
          ],
          FutureBuilder<PartsOverview>(
            future: overview,
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                if (snapshot.hasError) return Text('Gagal mengambil data: ${snapshot.error}');
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              final enabled = !busy && pending == null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading('Katalog Komponen'),
                  OutlinedButton.icon(
                    onPressed: enabled ? () => createPart(data) : null,
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('Tambah Komponen'),
                  ),
                  if (data.parts.isEmpty) const Text('Katalog komponen masih kosong.')
                  else for (final part in data.parts)
                    Card(child: ListTile(
                      title: Text(partLabel(part['id'] as String?, data)),
                      subtitle: Text('Kategori: ${part['category']}'
                        '\nSpesifikasi: ${part['specifications'] ?? '-'}'),
                      isThreeLine: true,
                    )),
                  heading('Stok per Lokasi'),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    OutlinedButton.icon(
                      onPressed: enabled ? () => receiveStock(data) : null,
                      icon: const Icon(Icons.inventory_2_outlined),
                      label: const Text('Terima Stok'),
                    ),
                    FilledButton.icon(
                      onPressed: enabled ? () => transferStock(data) : null,
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('Transfer'),
                    ),
                  ]),
                  if (data.stock.isEmpty) const Text('Belum ada stok tercatat.')
                  else for (final row in data.stock)
                    Card(child: ListTile(
                      leading: const Icon(Icons.inventory_2),
                      title: Text(partLabel(row['component_id'] as String?, data)),
                      subtitle: Text(locationLabel(row['location_id'] as String?, data)),
                      trailing: Text('${row['quantity']} pcs'),
                    )),
                  heading('Kekurangan Komponen'),
                  if (data.shortages.isEmpty) const Text('Belum ada laporan.')
                  else for (final row in data.shortages)
                    Card(child: ListTile(
                      title: Text(row['requested_name']?.toString() ?? '-'),
                      subtitle: Text('Kurang ${row['required_quantity']} • ${row['status']}'),
                    )),
                  heading('Riwayat Transfer'),
                  if (data.transfers.isEmpty) const Text('Belum ada transfer.')
                  else for (final row in data.transfers)
                    Card(child: ListTile(
                      title: Text(partLabel(row['component_id'] as String?, data)),
                      subtitle: Text(
                        '${locationLabel(row['from_location_id'] as String?, data)}'
                        ' → ${locationLabel(row['to_location_id'] as String?, data)}'
                        '\n${row['reason']}'),
                      trailing: Text('${row['quantity']} pcs'),
                      isThreeLine: true,
                    )),
                  heading('Pengadaan'),
                  FilledButton.icon(
                    onPressed: enabled ? () => purchase(data) : null,
                    icon: const Icon(Icons.shopping_cart_outlined),
                    label: const Text('Ajukan Pengadaan'),
                  ),
                  if (data.purchases.isEmpty) const Text('Belum ada permintaan.')
                  else for (final row in data.purchases)
                    Card(child: ListTile(
                      title: Text(partLabel(row['component_id'] as String?, data)),
                      subtitle: Text('Jumlah: ${row['quantity']} • ${row['status']}'
                          '\nLokasi: ${locationLabel(row['target_location_id'] as String?, data)}'),
                      isThreeLine: true,
                      trailing: ['received','cancelled'].contains(row['status'])
                          ? null : TextButton(
                              onPressed: enabled ? () => purchaseStatus(row) : null,
                              child: const Text('Ubah'),
                            ),
                    )),
                ],
              );
            },
          ),
        ],
      ],
    ),
  );
}
