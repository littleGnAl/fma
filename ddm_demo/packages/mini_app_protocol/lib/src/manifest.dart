final class MiniAppManifest {
  const MiniAppManifest({
    required this.schemaVersion,
    required this.appId,
    required this.version,
    required this.buildId,
    required this.runtimeId,
    required this.hostApiVersion,
    required this.entryRoute,
    required this.modules,
    required this.routes,
    required this.assets,
  });

  factory MiniAppManifest.fromJson(Map<String, Object?> json) {
    final modules = _mapOfObjects(
      json,
      'modules',
    ).map((key, value) => MapEntry(key, MiniAppModuleManifest.fromJson(value)));
    final routes = _mapOfStrings(json, 'routes');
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
      entryRoute: _requiredString(json, 'entryRoute'),
      modules: Map<String, MiniAppModuleManifest>.unmodifiable(modules),
      routes: Map<String, String>.unmodifiable(routes),
      assets: Map<String, MiniAppAssetManifest>.unmodifiable(assets),
    );
  }

  final int schemaVersion;
  final String appId;
  final String version;
  final String buildId;
  final String runtimeId;
  final int hostApiVersion;
  final String entryRoute;
  final Map<String, MiniAppModuleManifest> modules;
  final Map<String, String> routes;
  final Map<String, MiniAppAssetManifest> assets;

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
      entryRoute: entryRoute,
      modules: modules,
      routes: routes,
      assets: assets,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'appId': appId,
    'version': version,
    'buildId': buildId,
    'runtimeId': runtimeId,
    'hostApiVersion': hostApiVersion,
    'entryRoute': entryRoute,
    'modules': <String, Object?>{
      for (final entry in modules.entries) entry.key: entry.value.toJson(),
    },
    'routes': <String, Object?>{...routes},
    'assets': <String, Object?>{
      for (final entry in assets.entries) entry.key: entry.value.toJson(),
    },
  };
}

final class MiniAppModuleManifest {
  const MiniAppModuleManifest({
    required this.file,
    required this.sha256,
    required this.size,
    required this.libraryPrefix,
  });

  factory MiniAppModuleManifest.fromJson(Map<String, Object?> json) {
    return MiniAppModuleManifest(
      file: _requiredString(json, 'file'),
      sha256: _requiredString(json, 'sha256'),
      size: _requiredInt(json, 'size'),
      libraryPrefix: _requiredString(json, 'libraryPrefix'),
    );
  }

  final String file;
  final String sha256;
  final int size;
  final String libraryPrefix;

  Map<String, Object?> toJson() => <String, Object?>{
    'file': file,
    'sha256': sha256,
    'size': size,
    'libraryPrefix': libraryPrefix,
  };
}

final class MiniAppAssetManifest {
  const MiniAppAssetManifest({required this.sha256, required this.size});

  factory MiniAppAssetManifest.fromJson(Map<String, Object?> json) {
    return MiniAppAssetManifest(
      sha256: _requiredString(json, 'sha256'),
      size: _requiredInt(json, 'size'),
    );
  }

  final String sha256;
  final int size;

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

Map<String, String> _mapOfStrings(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! Map<String, Object?>) {
    throw FormatException('$key must be an object.');
  }
  return value.map((entryKey, entryValue) {
    if (entryValue is! String || entryValue.isEmpty) {
      throw FormatException('$key.$entryKey must be a non-empty string.');
    }
    return MapEntry(entryKey, entryValue);
  });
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
