import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../features/chargers/presentation/charger_create_screen.dart';
import '../features/chargers/presentation/charger_detail_screen.dart';
import '../features/chargers/presentation/charger_scan_screen.dart';
import '../features/chargers/presentation/charger_list_screen.dart';
import '../features/chargers/presentation/qr_label_selection_screen.dart';
import '../features/import/presentation/charger_import_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/backup/presentation/backup_screen.dart';
import '../features/operators/presentation/operator_screen.dart';
import '../features/cloud/presentation/cloud_screen.dart';
import '../features/cloud/presentation/cloud_operators_screen.dart';
import '../features/cloud/presentation/cloud_invite_activation_screen.dart';
import '../features/cloud/presentation/cloud_pilot_charger_screen.dart';
import '../features/cloud/presentation/legacy_migration_screen.dart';
import '../features/cloud/presentation/legacy_inventory_screen.dart';
import '../features/workflows/presentation/charger_workflow_screen.dart';
import '../features/workflows/presentation/workshop_parts_screen.dart';
import '../features/workflows/presentation/pending_workflows_screen.dart';

final _router = GoRouter(routes: [
  GoRoute(path: '/', builder: (context, state) => const DashboardScreen()),
  GoRoute(path: '/chargers', builder: (context, state) => const ChargerListScreen()),
  GoRoute(path: '/chargers/new', builder: (context, state) => const ChargerCreateScreen()),
  GoRoute(path: '/chargers/labels', builder: (context, state) => const QrLabelSelectionScreen()),
  GoRoute(path: '/chargers/import', builder: (context, state) => const ChargerImportScreen()),
  GoRoute(path: '/scan', builder: (context, state) => const ChargerScanScreen()),
  GoRoute(path: '/backup', builder: (context, state) => const BackupScreen()),
  GoRoute(path: '/workshop/parts', builder: (context, state) => const WorkshopPartsScreen()),
  GoRoute(path: '/workshop/pending', builder: (context, state) => const PendingWorkflowsScreen()),
  GoRoute(
    path: '/chargers/:id/workflow',
    builder: (context, state) => ChargerWorkflowScreen(
      chargerId: state.pathParameters['id']!,
    ),
  ),
  GoRoute(path: '/legacy/migrate', builder: (context, state) => const LegacyMigrationScreen()),
  GoRoute(path: '/legacy/inventory', builder: (context, state) => const LegacyInventoryScreen()),
  GoRoute(path: '/operators', builder: (context, state) => const OperatorScreen()),
  GoRoute(path: '/cloud', builder: (context, state) => const CloudScreen()),
  GoRoute(path: '/cloud/activate', builder: (context, state) => const CloudInviteActivationScreen()),
  GoRoute(
    path: '/cloud/pilot/:organizationId/new',
    builder: (context, state) => CloudPilotChargerScreen(
      organizationId: state.pathParameters['organizationId']!,
    ),
  ),
  GoRoute(
    path: '/cloud/operators/:organizationId',
    builder: (context, state) => CloudOperatorsScreen(
      organizationId: state.pathParameters['organizationId']!,
    ),
  ),
  GoRoute(
    path: '/chargers/:id/edit',
    builder: (context, state) => ChargerCreateScreen(chargerId: state.pathParameters['id']),
  ),
  GoRoute(
    path: '/chargers/:id',
    builder: (context, state) => ChargerDetailScreen(chargerId: state.pathParameters['id']!),
  ),
]);

class DcmsApp extends StatelessWidget {
  const DcmsApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'DCMS',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0B1220),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF2563EB),
        brightness: Brightness.dark,
        surface: const Color(0xFF17263B),
      ),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF0B1220)),
      cardTheme: CardThemeData(
        color: const Color(0xFF17263B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    routerConfig: _router,
  );
}
