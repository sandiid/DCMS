import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dcms_navigation_shell.dart';
import 'dcms_theme.dart';
import 'navigation_rules.dart';

import '../core/cloud/cloud_runtime.dart';
import '../features/auth/presentation/dcms_account_screen.dart';
import '../features/auth/presentation/dcms_login_screen.dart';
import '../features/backup/presentation/backup_screen.dart';
import '../features/chargers/data/charger_audit_repository.dart';
import '../features/chargers/presentation/charger_create_screen.dart';
import '../features/chargers/presentation/charger_detail_screen.dart';
import '../features/chargers/presentation/charger_list_screen.dart';
import '../features/chargers/presentation/charger_scan_screen.dart';
import '../features/chargers/presentation/qr_label_selection_screen.dart';
import '../features/cloud/presentation/cloud_invite_activation_screen.dart';
import '../features/cloud/presentation/cloud_operators_screen.dart';
import '../features/cloud/presentation/cloud_pilot_charger_screen.dart';
import '../features/cloud/presentation/cloud_screen.dart';
import '../features/cloud/presentation/legacy_inventory_screen.dart';
import '../features/cloud/presentation/legacy_migration_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/import/presentation/charger_import_screen.dart';
import '../features/operators/presentation/operator_screen.dart';
import '../features/workflows/presentation/charger_workflow_screen.dart';
import '../features/workflows/presentation/pending_workflows_screen.dart';
import '../features/workflows/presentation/workshop_parts_screen.dart';

/// GoRouter re-evaluates the auth gate whenever Supabase changes session.
/// All protected routes are inside one persistent navigation shell.
class _DcmsAuthRefresh extends ChangeNotifier {
  _DcmsAuthRefresh(SupabaseClient? client, VoidCallback onChanged) {
    _subscription = client?.auth.onAuthStateChange.listen((_) {
      onChanged();
      notifyListeners();
    }, onError: (Object error) {
      notifyListeners();
    });
  }

  StreamSubscription<AuthState>? _subscription;

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

class DcmsApp extends ConsumerStatefulWidget {
  const DcmsApp({super.key});

  @override
  ConsumerState<DcmsApp> createState() => _DcmsAppState();
}

class _DcmsAppState extends ConsumerState<DcmsApp> {
  late final _DcmsAuthRefresh _authRefresh;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _authRefresh = _DcmsAuthRefresh(CloudRuntime.client, () {
      if (!mounted) return;
      // Prevent a previous account's cached Riverpod inventory/detail
      // from being displayed if another operator logs into this device.
      ref.invalidate(chargerCountProvider);
      ref.invalidate(chargerSearchProvider);
      ref.invalidate(chargerElectricalFilterProvider);
      ref.invalidate(chargerConditionFilterProvider);
      ref.invalidate(chargerConditionMapProvider);
      ref.invalidate(chargerConditionDetailProvider);
      ref.invalidate(dcmsDashboardProvider);
      ref.invalidate(chargerListProvider);
      ref.invalidate(chargerDetailProvider);
      ref.invalidate(chargerPhotosProvider);
      ref.invalidate(chargerAuditProvider);
    });

    _router = GoRouter(
      initialLocation: '/',
      refreshListenable: _authRefresh,
      redirect: (context, state) => dcmsRouteRedirect(
        path: state.uri.path,
        cloudReady: CloudRuntime.isReady,
        signedIn: CloudRuntime.client?.auth.currentSession != null,
      ),
      routes: [
        GoRoute(
          path: '/login',
          builder: (context, state) => const DcmsLoginScreen(),
        ),
        GoRoute(
          path: '/setup',
          builder: (context, state) => const DcmsSetupScreen(),
        ),
        GoRoute(
          path: '/cloud/activate',
          builder: (context, state) => const CloudInviteActivationScreen(),
        ),
        ShellRoute(
          builder: (context, state, child) => DcmsNavigationShell(
            currentPath: state.uri.path,
            child: child,
          ),
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => const DashboardScreen(),
            ),
            GoRoute(
              path: '/chargers',
              builder: (context, state) => const ChargerListScreen(),
            ),
            GoRoute(
              path: '/chargers/new',
              builder: (context, state) => const ChargerCreateScreen(),
            ),
            GoRoute(
              path: '/chargers/labels',
              builder: (context, state) => const QrLabelSelectionScreen(),
            ),
            GoRoute(
              path: '/chargers/import',
              builder: (context, state) => const ChargerImportScreen(),
            ),
            GoRoute(
              path: '/scan',
              builder: (context, state) => const ChargerScanScreen(),
            ),
            GoRoute(
              path: '/workshop/parts',
              builder: (context, state) => const WorkshopPartsScreen(),
            ),
            GoRoute(
              path: '/workshop/pending',
              builder: (context, state) => const PendingWorkflowsScreen(),
            ),
            GoRoute(
              path: '/account',
              builder: (context, state) => const DcmsAccountScreen(),
            ),
            GoRoute(
              path: '/backup',
              builder: (context, state) => const BackupScreen(),
            ),
            GoRoute(
              path: '/legacy/migrate',
              builder: (context, state) => const LegacyMigrationScreen(),
            ),
            GoRoute(
              path: '/legacy/inventory',
              builder: (context, state) => const LegacyInventoryScreen(),
            ),
            GoRoute(
              path: '/operators',
              builder: (context, state) => const OperatorScreen(),
            ),
            GoRoute(
              path: '/cloud',
              builder: (context, state) => const CloudScreen(),
            ),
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
              builder: (context, state) => ChargerCreateScreen(
                chargerId: state.pathParameters['id'],
              ),
            ),
            GoRoute(
              path: '/chargers/:id/workflow',
              builder: (context, state) => ChargerWorkflowScreen(
                chargerId: state.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: '/chargers/:id',
              builder: (context, state) => ChargerDetailScreen(
                chargerId: state.pathParameters['id']!,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    _router.dispose();
    _authRefresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'DCMS | Charger Manager',
    debugShowCheckedModeBanner: false,
    theme: buildDcmsTheme(),
    routerConfig: _router,
  );
}
