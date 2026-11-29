import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/app/dcms_navigation_shell.dart';
import 'package:dcms/app/dcms_theme.dart';
import 'package:dcms/features/auth/presentation/dcms_login_screen.dart';

void main() {
  testWidgets('five bottom destinations fit a narrow Android viewport',
      (tester) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildDcmsTheme(),
      home: const DcmsNavigationShell(
        currentPath: '/chargers/123',
        child: Scaffold(
          body: Center(child: Text('Charger detail')),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Charger'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Spare Part'), findsOneWidget);
    expect(find.text('Akun'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login form fits small portrait viewport without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildDcmsTheme(),
      home: const DcmsLoginScreen(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Selamat datang kembali'), findsOneWidget);
    expect(find.text('Email operator'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Masuk ke Dashboard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
