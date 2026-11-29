/// Identity, compatibility requirements, and payload declarations of an `.fma`.
///
/// The package builder and verifier validate the supported schema, paths, and
/// payload metadata. This model does not define application routes.
final class MiniAppManifest {
  /// Creates manifest data without validating it or copying its payload maps.
  const MiniAppManifest({
    required this.schemaVersion,
    required this.appId,
    required this.version,
    required this.buildId,
    required this.runtimeId,
    required this.hostApiVersion,
    required this.modules,
    required this.assets,
  });

  /// Parses a manifest and creates unmodifiable payload maps.
  ///
  /// Throws [FormatException] for missing fields, incorrect types, or empty
  /// required strings. The builder or verifier checks schema, compatibility,
  /// paths, hashes, and sizes.
  factory MiniAppManifest.fromJson(Map<String, Object?> json) {
    final modules = _mapOfObjects(
      json,
      'modules',
    ).map((key, value) => MapEntry(key, MiniAppModuleManifest.fromJson(value)));
    final assets = _mapOfObjects(
      json,
      'assets',
    ).map((key, value) => MapEntry(key, MiniAppAssetManifest.fromJson(value)));
    return MiniAppManifest(
      schemaVersion: _requiredInt(json, 'schemaVersion'),
      appId: _requiredString(json, 'appId'),
      version: _requiredString(json, 'version'),
      buildId: _requiredString(json, 'buildId'),
      runtimeId: _requiredString(json, 'runtimeId'),
      hostApiVersion: _requiredInt(json, 'hostApiVersion'),
      modules: Map<String, MiniAppModuleManifest>.unmodifiable(modules),
      assets: Map<String, MiniAppAssetManifest>.unmodifiable(assets),
    );
  }

  /// Manifest format version; the current package format requires `2`.
  final int schemaVersion;

  /// Stable application identity shared by its published versions.
  final String appId;

  /// Application version represented by this package.
  final String version;

  /// Build identifier within the application version.
  final String buildId;

  /// Compatibility identifier that must match the loading host runtime.
  final String runtimeId;

  /// Host API protocol version required by this package.
  final int hostApiVersion;

  /// Module declarations keyed by logical module name, such as `main`.
  final Map<String, MiniAppModuleManifest> modules;

  /// Resource declarations keyed by relative path without the `assets/` prefix.
  final Map<String, MiniAppAssetManifest> assets;

  /// Returns a manifest with [modules] and [assets] as its payload declarations.
  ///
  /// Keeps the identity and compatibility fields. The maps are used without
  /// validation or copying, and the original manifest is unchanged.
  MiniAppManifest withPayloadMetadata({
    required Map<String, MiniAppModuleManifest> modules,
    required Map<String, MiniAppAssetManifest> assets,
  }) {
    return MiniAppManifest(
      schemaVersion: schemaVersion,
      appId: appId,
      version: version,
      buildId: buildId,
      runtimeId: runtimeId,
      hostApiVersion: hostApiVersion,
      modules: modules,
      assets: assets,
    );
  }

  /// Returns the manifest and payload declarations as JSON-compatible fields.
  ///
  /// Serialization does not validate or canonicalize the manifest.
  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'appId': appId,
    'version': version,
    'buildId': buildId,
    'runtimeId': runtimeId,
    'hostApiVersion': hostApiVersion,
    'modules': <String, Object?>{
      for (final entry in modules.entries) entry.key: entry.value.toJson(),
    },
    'assets': <String, Object?>{
      for (final entry in assets.entries) entry.key: entry.value.toJson(),
    },
  };
}

/// Location, integrity metadata, and compiler namespace for a code module.
final class MiniAppModuleManifest {
  /// Creates module metadata without validation.
  ///
  /// The package builder replaces [sha256] and [size] using the supplied bytes.
  const MiniAppModuleManifest({
    required this.file,
    required this.sha256,
    required this.size,
    required this.libraryPrefix,
  });

  /// Parses module metadata.
  ///
  /// Throws [FormatException] for missing fields, incorrect types, or empty
  /// required strings. The builder or verifier checks archive paths, hash
  /// syntax, and non-negative sizes.
  factory MiniAppModuleManifest.fromJson(Map<String, Object?> json) {
    return MiniAppModuleManifest(
      file: _requiredString(json, 'file'),
      sha256: _requiredString(json, 'sha256'),
      size: _requiredInt(json, 'size'),
      libraryPrefix: _requiredString(json, 'libraryPrefix'),
    );
  }

  /// Relative archive path of the bytecode file under `modules/`.
  final String file;

  /// Lowercase hexadecimal SHA-256 digest of the uncompressed payload.
  final String sha256;

  /// Length of the uncompressed payload in bytes.
  final int size;

  /// Compiler namespace prefix assigned to the module's libraries.
  final String libraryPrefix;

  /// Returns the module declaration as JSON-compatible fields.
  Map<String, Object?> toJson() => <String, Object?>{
    'file': file,
    'sha256': sha256,
    'size': size,
    'libraryPrefix': libraryPrefix,
  };
}

/// Integrity metadata for a resource declared in [MiniAppManifest.assets].
final class MiniAppAssetManifest {
  /// Creates resource metadata without validation.
  ///
  /// The package builder replaces [sha256] and [size] using the supplied bytes.
  const MiniAppAssetManifest({required this.sha256, required this.size});

  /// Parses resource metadata.
  ///
  /// Throws [FormatException] for missing fields, incorrect types, or an empty
  /// hash. The builder or verifier checks hash syntax and non-negative size.
  factory MiniAppAssetManifest.fromJson(Map<String, Object?> json) {
    return MiniAppAssetManifest(
      sha256: _requiredString(json, 'sha256'),
      size: _requiredInt(json, 'size'),
    );
  }

  /// Lowercase hexadecimal SHA-256 digest of the uncompressed payload.
  final String sha256;

  /// Length of the uncompressed payload in bytes.
  final int size;

  /// Returns the resource declaration as JSON-compatible fields.
  Map<String, Object?> toJson() => <String, Object?>{
    'sha256': sha256,
    'size': size,
  };
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('$key must be a non-empty string.');
  }
  return value;
}

int _requiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('$key must be an integer.');
  }
  return value;
}

Map<String, Map<String, Object?>> _mapOfObjects(
  Map<String, Object?> json,
  String key,
) {
  final value = json[key];
  if (value is! Map<String, Object?>) {
    throw FormatException('$key must be an object.');
  }
  return value.map((entryKey, entryValue) {
    if (entryValue is! Map<String, Object?>) {
      throw FormatException('$key.$entryKey must be an object.');
    }
    return MapEntry(entryKey, entryValue);
  });
}
