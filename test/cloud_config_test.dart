import 'package:flutter_test/flutter_test.dart';

import 'package:dcms/core/cloud/cloud_runtime.dart';
import 'package:dcms/features/cloud/data/cloud_catalog_repository.dart';

const dcmsUrl = 'https://liokietykricwhdgohsd.supabase.co';

void main() {
  group('CloudConfig', () {
    test('missing key disables cloud without disabling offline app', () {
      const config = CloudConfig(url: dcmsUrl, publishableKey: '');
      expect(config.validationError, isNotNull);
    });

    test('only a publishable key is accepted in Flutter', () {
      const publishable = CloudConfig(
        url: dcmsUrl,
        publishableKey: 'sb_publishable_demo_test_key',
      );
      const secret = CloudConfig(
        url: dcmsUrl,
        publishableKey: 'sb_secret_should_never_be_bundled',
      );
      const legacyAdmin = CloudConfig(
        url: dcmsUrl,
        publishableKey: 'service_role',
      );
      expect(publishable.validationError, isNull);
      expect(secret.validationError, isNotNull);
      expect(legacyAdmin.validationError, isNotNull);
    });

    test('the supplied URL must match the DCMS Supabase project', () {
      const otherProject = CloudConfig(
        url: 'https://another-project.supabase.co',
        publishableKey: 'sb_publishable_test',
      );
      const http = CloudConfig(
        url: 'http://liokietykricwhdgohsd.supabase.co',
        publishableKey: 'sb_publishable_test',
      );
      expect(otherProject.validationError, isNotNull);
      expect(http.validationError, isNotNull);
    });
  });

  group('Cloud read-only models', () {
    test('membership uses organization name and role from server data', () {
      final member = CloudMembership.fromJson({
        'organization_id': 'org-123',
        'role': 'supervisor',
        'organizations': {'name': 'DCMS Workshop'},
      });
      expect(member.organizationName, 'DCMS Workshop');
      expect(member.organizationId, 'org-123');
      expect(member.roleLabel, 'Supervisor');
    });

    test('charger model preserves stable identity', () {
      final charger = CloudCharger.fromJson({
        'id': 'charger-uuid',
        'asset_code': 'CHG-0012',
        'brand': 'Demo',
        'model': null,
        'serial_number': null,
      });
      expect(charger.id, 'charger-uuid');
      expect(charger.assetCode, 'CHG-0012');
      expect(charger.model, isNull);
    });
  });
}
