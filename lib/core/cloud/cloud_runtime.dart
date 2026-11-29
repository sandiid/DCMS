import 'package:supabase_flutter/supabase_flutter.dart';

/// Cloud is opt-in at build time. The existing SQLite app remains available
/// without a cloud key, including on devices that are temporarily offline.
///
/// A publishable key is not a secret. Never accept service_role or sb_secret
/// values in an Android binary; authorization still relies on database RLS.
class CloudConfig {
  const CloudConfig({
    required this.url,
    required this.publishableKey,
  });

  static const fromBuild = CloudConfig(
    url: String.fromEnvironment(
      'SUPABASE_URL',
      defaultValue: 'https://liokietykricwhdgohsd.supabase.co',
    ),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  final String url;
  final String publishableKey;

  String? get validationError {
    if (publishableKey.trim().isEmpty) {
      return 'SUPABASE_PUBLISHABLE_KEY belum diberikan saat build.';
    }
    if (!publishableKey.startsWith('sb_publishable_') ||
        publishableKey.contains('REPLACE_WITH')) {
      return 'Gunakan publishable key (sb_publishable_), bukan secret/service_role.';
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'liokietykricwhdgohsd.supabase.co' ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return 'SUPABASE_URL harus mengarah ke proyek DCMS yang disetujui.';
    }
    return null;
  }
}

class CloudRuntime {
  CloudRuntime._();

  static bool _ready = false;
  static bool _cloudRequested = false;
  static String? startupError;

  static bool get isReady => _ready;
  // Never silently resume SQLite writes if a configured cloud startup fails.
  static bool get shouldUseCloud => _cloudRequested;
  static SupabaseClient? get client => _ready ? Supabase.instance.client : null;

  static Future<void> initialize() async {
    const config = CloudConfig.fromBuild;
    final validation = config.validationError;
    if (validation != null) {
      _cloudRequested = false;
      startupError = validation;
      return;
    }
    _cloudRequested = true;
    try {
      await Supabase.initialize(
        url: config.url,
        anonKey: config.publishableKey,
      );
      _ready = true;
      startupError = null;
    } catch (error) {
      // Never block startup of the existing local-first application.
      _ready = false;
      startupError = 'Inisialisasi Supabase gagal: $error';
    }
  }
}
