/// Package information shared by build catalogs and published releases.
final class MiniAppPackageMetadata {
  const MiniAppPackageMetadata({
    required this.version,
    required this.buildId,
    required this.runtimeId,
    required this.packageUrl,
    required this.packageSha256,
    required this.packageSize,
  });

  factory MiniAppPackageMetadata.fromJson(Object? value) {
    final json = _object(value, 'package metadata');
    final size = json['packageSize'];
    if (size is! int || size < 0) {
      throw const FormatException(
        'packageSize must be a non-negative integer.',
      );
    }
    return MiniAppPackageMetadata(
      version: _string(json, 'version'),
      buildId: _string(json, 'buildId'),
      runtimeId: _string(json, 'runtimeId'),
      packageUrl: _string(json, 'packageUrl'),
      packageSha256: _string(json, 'packageSha256'),
      packageSize: size,
    );
  }

  final String version;
  final String buildId;
  final String runtimeId;
  final String packageUrl;
  final String packageSha256;
  final int packageSize;

  Map<String, Object?> toJson() => {
    'version': version,
    'buildId': buildId,
    'runtimeId': runtimeId,
    'packageUrl': packageUrl,
    'packageSha256': packageSha256,
    'packageSize': packageSize,
  };
}

/// Available packages; the catalog does not select a published version.
final class MiniAppVersionCatalog {
  MiniAppVersionCatalog({
    required this.appId,
    required Map<String, MiniAppPackageMetadata> releases,
  }) : releases = Map.unmodifiable(releases);

  factory MiniAppVersionCatalog.fromJson(Object? value) {
    final json = _document(value, 'version catalog');
    final releases = _object(json['releases'], 'releases').map((key, value) {
      final metadata = MiniAppPackageMetadata.fromJson(value);
      if (metadata.version != key) {
        throw const FormatException(
          'Catalog key does not match package version.',
        );
      }
      return MapEntry(key, metadata);
    });
    return MiniAppVersionCatalog(
      appId: _string(json, 'appId'),
      releases: releases,
    );
  }

  final String appId;
  final Map<String, MiniAppPackageMetadata> releases;

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'appId': appId,
    'releases': {
      for (final entry in releases.entries) entry.key: entry.value.toJson(),
    },
  };
}

/// The server's published selection returned to the SDK.
final class MiniAppReleaseMetadata {
  const MiniAppReleaseMetadata({required this.appId, required this.active});

  factory MiniAppReleaseMetadata.fromJson(Object? value) {
    final json = _document(value, 'release metadata');
    return MiniAppReleaseMetadata(
      appId: _string(json, 'appId'),
      active: MiniAppPackageMetadata.fromJson(json['active']),
    );
  }

  final String appId;
  final MiniAppPackageMetadata active;

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'appId': appId,
    'active': active.toJson(),
  };
}

Map<String, Object?> _document(Object? value, String name) {
  final json = _object(value, name);
  if (json['schemaVersion'] != 1) {
    throw FormatException('Unsupported $name schema.');
  }
  return json;
}

Map<String, Object?> _object(Object? value, String name) {
  if (value is! Map<String, Object?>) {
    throw FormatException('Invalid $name.');
  }
  return value;
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('$key must be a non-empty string.');
  }
  return value;
}
