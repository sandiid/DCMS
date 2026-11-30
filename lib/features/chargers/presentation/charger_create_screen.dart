import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../data/charger_repository.dart';
import '../data/asset_catalog_repository.dart';
import 'charger_detail_screen.dart';
import '../data/charger_audit_repository.dart';
import 'charger_list_screen.dart';
import '../../dashboard/presentation/dashboard_screen.dart';

class ChargerCreateScreen extends ConsumerStatefulWidget {
  const ChargerCreateScreen({super.key, this.chargerId});

  final String? chargerId;

  @override
  ConsumerState<ChargerCreateScreen> createState() => _ChargerCreateScreenState();
}

class _ChargerCreateScreenState extends ConsumerState<ChargerCreateScreen> {
  final formKey = GlobalKey<FormState>();
  final brand = TextEditingController();
  final model = TextEditingController();
  final serial = TextEditingController();
  final voltage = TextEditingController();
  final current = TextEditingController();
  final notes = TextEditingController();
  String chargerType = 'unknown';
  String? ownerId;
  String? locationId;
  List<AssetCatalogOption> owners = [];
  List<AssetCatalogOption> locations = [];
  bool saving = false;
  int? loadedRowVersion;
  final String createOperationId = const Uuid().v4();
  bool loading = false;
  String? loadError;

  @override
  void initState() {
    super.initState();
    loading = true;
    loadInitial();
  }

  Future<void> loadInitial() async {
    try {
      final catalog = ref.read(assetCatalogRepositoryProvider);
      final loadedOwners = await catalog.owners();
      final loadedLocations = await catalog.locations();
      final id = widget.chargerId;
      final row = id == null
          ? null
          : await ref.read(chargerRepositoryProvider).getById(id);
      if (!mounted) return;
      if (id != null && row == null) {
        setState(() {
          loadError = 'Charger tidak ditemukan';
          loading = false;
        });
        return;
      }
      if (row != null) {
        loadedRowVersion = (row['row_version'] as num?)?.toInt();
        brand.text = row['brand'] as String? ?? '';
        model.text = row['model'] as String? ?? '';
        serial.text = row['serial_number'] as String? ?? '';
        voltage.text = row['voltage']?.toString() ?? '';
        current.text = row['current']?.toString() ?? '';
        notes.text = row['notes'] as String? ?? '';
      }
      setState(() {
        owners = loadedOwners;
        locations = loadedLocations;
        ownerId = row?['owner_id'] as String?;
        locationId = row?['location_id'] as String?;
        chargerType = row?['charger_type'] as String? ?? 'unknown';
        if (!['unknown', 'transformer', 'hf'].contains(chargerType)) {
          chargerType = 'unknown';
        }
        loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loadError = error.toString();
        loading = false;
      });
    }
  }

  Future<void> addCatalogOption({required bool isOwner}) async {
    var enteredName = '';
    final dialogForm = GlobalKey<FormState>();
    var type = isOwner ? 'company' : 'workshop';

    try {
      final selection = await showDialog<({String name, String type})>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(isOwner ? 'Tambah Pemilik' : 'Tambah Lokasi'),
            content: Form(
              key: dialogForm,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    autofocus: true,
                    onChanged: (value) => enteredName = value,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: isOwner ? 'Nama pemilik' : 'Nama lokasi',
                    ),
                    validator: (value) =>
                        value == null || value.trim().isEmpty ? 'Nama wajib diisi' : null,
                  ),
                  DropdownButtonFormField<String>(
                    value: type,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Kategori'),
                    items: isOwner
                        ? const [
                            DropdownMenuItem(value: 'company', child: Text('Perusahaan')),
                            DropdownMenuItem(value: 'customer', child: Text('Pelanggan')),
                          ]
                        : const [
                            DropdownMenuItem(value: 'workshop', child: Text('Workshop')),
                            DropdownMenuItem(value: 'customer_site', child: Text('Lokasi pelanggan')),
                            DropdownMenuItem(value: 'internal', child: Text('Area internal')),
                            DropdownMenuItem(value: 'other', child: Text('Lainnya')),
                          ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => type = value);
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
                  if (!dialogForm.currentState!.validate()) return;
                  Navigator.pop(dialogContext, (name: enteredName.trim(), type: type));
                },
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      );
      if (selection == null || !mounted) return;
      final catalog = ref.read(assetCatalogRepositoryProvider);
      final saved = isOwner
          ? await catalog.addOwner(name: selection.name, type: selection.type)
          : await catalog.addLocation(name: selection.name, type: selection.type);
      if (!mounted) return;
      setState(() {
        if (isOwner) {
          if (!owners.any((item) => item.id == saved.id)) owners.add(saved);
          owners.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          ownerId = saved.id;
        } else {
          if (!locations.any((item) => item.id == saved.id)) locations.add(saved);
          locations.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          locationId = saved.id;
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menambahkan data: $error')),
      );
    }
  }

  @override
  void dispose() {
    for (final c in [brand, model, serial, voltage, current, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  double? parseOptional(String value) =>
      value.trim().isEmpty ? null : double.tryParse(value.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final editing = widget.chargerId != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit Charger' : 'Tambah Charger'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(
            editing ? '/chargers/${widget.chargerId}' : '/chargers',
          ),
        ),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
              ? Center(child: Text(loadError!))
              : Form(
                  key: formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (editing)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text('ID aset dan QR Code tidak akan berubah.'),
                        ),
                      TextFormField(
                        controller: brand,
                        decoration: const InputDecoration(labelText: 'Merk *'),
                        validator: (v) => v == null || v.trim().isEmpty ? 'Merk wajib diisi' : null,
                      ),
                      TextFormField(controller: model, decoration: const InputDecoration(labelText: 'Model (opsional)')),
                      TextFormField(controller: serial, decoration: const InputDecoration(labelText: 'Serial number (opsional)')),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: chargerType,
                        decoration: const InputDecoration(labelText: 'Jenis charger'),
                        items: const [
                          DropdownMenuItem(value: 'unknown', child: Text('Belum diketahui')),
                          DropdownMenuItem(value: 'transformer', child: Text('Transformer / konvensional')),
                          DropdownMenuItem(value: 'hf', child: Text('High Frequency (HF)')),
                        ],
                        onChanged: (v) => setState(() => chargerType = v ?? 'unknown'),
                      ),
                      const SizedBox(height: 20),
                      Text('Kepemilikan & Lokasi', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey('owner-$ownerId-${owners.length}'),
                        value: ownerId ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Pemilik charger'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Belum ditentukan')),
                          for (final owner in owners)
                            DropdownMenuItem(
                              value: owner.id,
                              child: Text(
                                '${owner.name} (${owner.type == 'company' ? 'Perusahaan' : 'Pelanggan'})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => ownerId = value == null || value.isEmpty ? null : value,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => addCatalogOption(isOwner: true),
                          icon: const Icon(Icons.add),
                          label: const Text('Tambah Pemilik'),
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        key: ValueKey('location-$locationId-${locations.length}'),
                        value: locationId ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Lokasi charger'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Belum ditentukan')),
                          for (final location in locations)
                            DropdownMenuItem(
                              value: location.id,
                              child: Text(location.name, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => locationId = value == null || value.isEmpty ? null : value,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => addCatalogOption(isOwner: false),
                          icon: const Icon(Icons.add_location_alt_outlined),
                          label: const Text('Tambah Lokasi'),
                        ),
                      ),
                      const Divider(height: 24),
                      TextFormField(
                        controller: voltage,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Tegangan nominal (V)'),
                        validator: (v) => v != null && v.trim().isNotEmpty &&
                                (parseOptional(v) == null || parseOptional(v)! <= 0)
                            ? 'Masukkan tegangan positif yang valid'
                            : null,
                      ),
                      TextFormField(
                        controller: current,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Arus nominal (A)'),
                        validator: (v) => v != null && v.trim().isNotEmpty &&
                                (parseOptional(v) == null || parseOptional(v)! <= 0)
                            ? 'Masukkan arus positif yang valid'
                            : null,
                      ),
                      TextFormField(
                        controller: notes,
                        maxLines: 3,
                        decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
                      ),
                      const SizedBox(height: 12),
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Kondisi Charger dihasilkan otomatis dari '
                            'pengujian, perbaikan, kekurangan part, dan '
                            'persetujuan kesiapan. Charger baru berstatus '
                            '"Belum di test". Untuk mengubahnya, buka '
                            'Detail Charger → Inspeksi, Kesiapan & Perbaikan.',
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: saving ? null : save,
                        icon: const Icon(Icons.save),
                        label: Text(saving ? 'Menyimpan...' : editing ? 'Simpan Perubahan' : 'Simpan Charger'),
                      ),
                    ],
                  ),
                ),
    );
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final repository = ref.read(chargerRepositoryProvider);
      final id = widget.chargerId;
      if (id == null) {
        final code = await repository.create(
          brand: brand.text.trim(), model: model.text.trim(),
          serialNumber: serial.text.trim(), chargerType: chargerType,
          voltage: parseOptional(voltage.text), current: parseOptional(current.text),
          notes: notes.text.trim(),
          ownerId: ownerId,
          locationId: locationId,
          operationId: createOperationId,
        );
        ref.invalidate(chargerListProvider);
        ref.invalidate(chargerCountProvider);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Charger $code berhasil disimpan')));
        context.go('/chargers');
      } else {
        await repository.update(
          id: id, brand: brand.text.trim(), model: model.text.trim(),
          serialNumber: serial.text.trim(), chargerType: chargerType,
          voltage: parseOptional(voltage.text), current: parseOptional(current.text),
          notes: notes.text.trim(),
          ownerId: ownerId,
          locationId: locationId,
          expectedRowVersion: loadedRowVersion,
        );
        ref.invalidate(chargerListProvider);
        ref.invalidate(chargerDetailProvider(id));
        ref.invalidate(chargerAuditProvider(id));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Data charger berhasil diperbarui')),
        );
        context.go('/chargers/$id');
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menyimpan: $error')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
