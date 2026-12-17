/// Package information shared by build catalogs and published releases.
final class MiniAppPackageMetadata {
  /// Creates metadata without validating its fields.
  const MiniAppPackageMetadata({
    required this.version,
    required this.buildId,
    required this.runtimeId,
    required this.packageUrl,
    required this.packageSha256,
    required this.packageSize,
  });

  /// Parses package metadata.
  ///
  /// Throws [FormatException] unless [value] has the required non-empty strings
  /// and a non-negative integer [packageSize]. Does not check URL or digest
  /// syntax or interpret version strings.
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

  /// Version of the application contained in the package.
  final String version;

  /// Identifier of the build within [version].
  final String buildId;

  /// Compatibility identifier required of the loading host.
  final String runtimeId;

  /// Download URL, which may be relative to the metadata URL.
  ///
  /// This model stores the string unchanged and does not restrict its scheme.
  final String packageUrl;

  /// Expected lowercase hexadecimal SHA-256 digest of the complete archive.
  final String packageSha256;

  /// Size of the complete archive in bytes, before decompression.
  final int packageSize;

  /// Returns JSON-compatible package fields without a schema wrapper.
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
  /// Creates a catalog with an unmodifiable copy of [releases].
  ///
  /// Does not validate [appId] or version keys.
  MiniAppVersionCatalog({
    required this.appId,
    required Map<String, MiniAppPackageMetadata> releases,
  }) : releases = Map.unmodifiable(releases);

  /// Parses a schema-1 version catalog.
  ///
  /// Throws [FormatException] for malformed fields, an unsupported schema, or
  /// a release key that differs from its package version. Ignores unknown
  /// fields.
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

  /// Stable identity of the application described by this document.
  final String appId;

  /// Available packages keyed by version; the map is unmodifiable.
  final Map<String, MiniAppPackageMetadata> releases;

  /// Returns a schema-1 catalog document.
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
  /// Creates release metadata without validating its fields.
  const MiniAppReleaseMetadata({required this.appId, required this.active});

  /// Parses a schema-1 release document and its selected package metadata.
  ///
  /// Throws [FormatException] for malformed required fields or an unsupported
  /// schema. Unknown fields are ignored.
  factory MiniAppReleaseMetadata.fromJson(Object? value) {
    final json = _document(value, 'release metadata');
    return MiniAppReleaseMetadata(
      appId: _string(json, 'appId'),
      active: MiniAppPackageMetadata.fromJson(json['active']),
    );
  }

  /// Stable identity of the application described by this document.
  final String appId;

  /// Package selected for new opens by the server.
  ///
  /// Existing runtime sessions may remain pinned to a different version.
  final MiniAppPackageMetadata active;

  /// Returns a schema-1 release document containing the selected package.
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
