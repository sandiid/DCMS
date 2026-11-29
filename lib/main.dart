import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/cloud/cloud_runtime.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await CloudRuntime.initialize();
  runApp(const ProviderScope(child: DcmsApp()));
}
