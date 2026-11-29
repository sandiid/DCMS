import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'dcms_theme.dart';
import 'navigation_rules.dart';

/// The navigation bar is owned by one shell, not recreated by each module.
/// Existing charger/QR/repair screens can keep their own app bars and forms.
class DcmsNavigationShell extends StatelessWidget {
  const DcmsNavigationShell({
    super.key,
    required this.child,
    required this.currentPath,
  });

  final Widget child;
  final String currentPath;

  static const paths = <String>[
    '/',
    '/chargers',
    '/scan',
    '/workshop/parts',
    '/account',
  ];

  @override
  Widget build(BuildContext context) {
    final selected = dcmsTabForPath(currentPath);
    return Scaffold(
      body: child,
      // On small Android screens the soft keyboard takes priority over
      // the tab bar so login/edit forms remain usable without overflow.
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : DecoratedBox(
        decoration: const BoxDecoration(
          color: DcmsPalette.surface,
          border: Border(top: BorderSide(
            color: DcmsPalette.border,
            width: 0.6,
          )),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: NavigationBar(
                selectedIndex: selected,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (index) {
                  final target = paths[index];
                  if (target != currentPath) {
                    context.go(target);
                  }
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.space_dashboard_outlined),
                    selectedIcon: Icon(Icons.space_dashboard_rounded),
                    label: 'Dashboard',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.battery_charging_full_outlined),
                    selectedIcon: Icon(Icons.battery_charging_full),
                    label: 'Charger',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.qr_code_scanner_outlined),
                    selectedIcon: Icon(Icons.qr_code_scanner),
                    label: 'Scan',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.inventory_2_outlined),
                    selectedIcon: Icon(Icons.inventory_2),
                    label: 'Spare Part',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person),
                    label: 'Akun',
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
