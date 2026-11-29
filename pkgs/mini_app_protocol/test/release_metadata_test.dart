import 'dart:convert';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:test/test.dart';

void main() {
  const package = MiniAppPackageMetadata(
    version: '1.2.3',
    buildId: 'release.1',
    runtimeId: 'test-runtime',
    packageUrl: '../packages/shop-1.2.3.fma',
    packageSha256: 'test-hash',
    packageSize: 42,
  );

  test(
    'a build catalog can be published without changing package metadata',
    () {
      final catalog = MiniAppVersionCatalog.fromJson(
        jsonDecode(
          jsonEncode(
            MiniAppVersionCatalog(
              appId: 'shop',
              releases: {'1.2.3': package},
            ).toJson(),
          ),
        ),
      );
      expect(catalog.toJson().containsKey('active'), isFalse);
      final published = MiniAppReleaseMetadata.fromJson(
        jsonDecode(
          jsonEncode(
            MiniAppReleaseMetadata(
              appId: catalog.appId,
              active: catalog.releases['1.2.3']!,
            ).toJson(),
          ),
        ),
      );
      expect(published.appId, 'shop');
      expect(published.active.toJson(), package.toJson());
    },
  );

  test('legacy initial publication state is not part of a version catalog', () {
    final catalog = MiniAppVersionCatalog.fromJson({
      'schemaVersion': 1,
      'appId': 'shop',
      'initialActiveVersion': '1.2.3',
      'releases': {'1.2.3': package.toJson()},
    });
    expect(catalog.toJson().containsKey('initialActiveVersion'), isFalse);
  });

  test('a catalog cannot publish a version under another version key', () {
    expect(
      () => MiniAppVersionCatalog.fromJson({
        'schemaVersion': 1,
        'appId': 'shop',
        'releases': {'9.9.9': package.toJson()},
      }),
      throwsFormatException,
    );
  });

  test(
    'unsupported catalog and release schemas fail at the protocol boundary',
    () {
      expect(
        () => MiniAppVersionCatalog.fromJson({
          'schemaVersion': 2,
          'appId': 'shop',
          'releases': {'1.2.3': package.toJson()},
        }),
        throwsFormatException,
      );
      expect(
        () => MiniAppReleaseMetadata.fromJson({
          'schemaVersion': 2,
          'appId': 'shop',
          'active': package.toJson(),
        }),
        throwsFormatException,
      );
    },
  );

  for (final malformed in [
    {...package.toJson(), 'version': ''},
    {...package.toJson(), 'packageUrl': null},
    {...package.toJson(), 'packageSize': -1},
    {...package.toJson(), 'packageSize': '42'},
  ]) {
    test('malformed published package metadata is rejected: $malformed', () {
      expect(
        () => MiniAppReleaseMetadata.fromJson({
          'schemaVersion': 1,
          'appId': 'shop',
          'active': malformed,
        }),
        throwsFormatException,
      );
    });
  }
}
