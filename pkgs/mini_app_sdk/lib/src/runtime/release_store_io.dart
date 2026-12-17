import 'dart:convert';
import 'dart:io';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as path;

import 'atomic_file_io.dart';
import 'release.dart';
import 'release_cache.dart';

/// Stores locally healthy releases as JSON files with hashed filenames.
///
/// Keeps the current record under `active/` and individual records under
/// `versions/` within [rootDirectory]. Server publication, package downloads,
/// and package eviction are handled separately.
final class FileMiniAppReleaseStore implements MiniAppReleaseStore {
  /// Uses [rootDirectory], creating directories as needed when writing.
  FileMiniAppReleaseStore(this.rootDirectory);

  /// The root directory for current and per-version metadata records.
  final Directory rootDirectory;

  /// Reads the current healthy record, or returns `null` if absent.
  ///
  /// Throws [FormatException] for invalid JSON, fields, or mismatched App and
  /// runtime identifiers. File I/O failures propagate.
  @override
  Future<MiniAppRelease?> read(String appId, String runtimeId) async {
    final file = _activeReleaseFile(appId, runtimeId);
    return _readRelease(
      file,
      expectedAppId: appId,
      expectedRuntimeId: runtimeId,
    );
  }

  /// Reads a recorded version, or returns `null` if absent.
  ///
  /// Throws [FormatException] for invalid content or a release whose cache key
  /// differs from [cacheKey]. File I/O failures propagate.
  @override
  Future<MiniAppRelease?> readVersion(String cacheKey) async {
    final release = await _readRelease(_versionFile(cacheKey));
    if (release != null && release.cacheKey != cacheKey) {
      throw const FormatException(
        'Cached version key does not match release content.',
      );
    }
    return release;
  }

  Future<MiniAppRelease?> _readRelease(
    File file, {
    String? expectedAppId,
    String? expectedRuntimeId,
  }) async {
    if (!await file.exists()) {
      return null;
    }
    final Object? decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Cached release must be a JSON object.');
    }
    final release = MiniAppRelease(
      appId: _requiredString(decoded, 'appId'),
      version: _requiredString(decoded, 'version'),
      buildId: _requiredString(decoded, 'buildId'),
      runtimeId: _requiredString(decoded, 'runtimeId'),
      packageUri: Uri.parse(_requiredString(decoded, 'packageUri')),
      packageSha256: _requiredString(decoded, 'packageSha256'),
      packageSize: _requiredInt(decoded, 'packageSize'),
    );
    if ((expectedAppId != null && release.appId != expectedAppId) ||
        (expectedRuntimeId != null && release.runtimeId != expectedRuntimeId)) {
      throw const FormatException('Cached release key does not match content.');
    }
    return release;
  }

  /// Writes [release]'s version record, then updates its current healthy record.
  ///
  /// Each file is replaced atomically; the two writes are not a transaction.
  /// Older version records remain available. File I/O failures propagate.
  @override
  Future<void> write(MiniAppRelease release) async {
    final content = utf8.encode(
      jsonEncode(<String, Object?>{
        'appId': release.appId,
        'version': release.version,
        'buildId': release.buildId,
        'runtimeId': release.runtimeId,
        'packageUri': release.packageUri.toString(),
        'packageSha256': release.packageSha256,
        'packageSize': release.packageSize,
      }),
    );
    await writeBytesAtomically(_versionFile(release.cacheKey), content);
    await writeBytesAtomically(
      _activeReleaseFile(release.appId, release.runtimeId),
      content,
    );
  }

  File _activeReleaseFile(String appId, String runtimeId) {
    final keyHash = sha256Hex(utf8.encode('$runtimeId/$appId'));
    return File(path.join(rootDirectory.path, 'active', '$keyHash.json'));
  }

  File _versionFile(String cacheKey) {
    final keyHash = sha256Hex(utf8.encode(cacheKey));
    return File(path.join(rootDirectory.path, 'versions', '$keyHash.json'));
  }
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
  if (value is! int || value < 0) {
    throw FormatException('$key must be a non-negative integer.');
  }
  return value;
}
