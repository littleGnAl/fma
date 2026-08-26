import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as path;

import 'release.dart';
import 'release_cache.dart';

final class FileMiniAppReleaseStore implements MiniAppReleaseStore {
  FileMiniAppReleaseStore(this.rootDirectory);

  final Directory rootDirectory;
  final Random _random = Random.secure();

  @override
  Future<MiniAppRelease?> read(String appId, String runtimeId) async {
    final file = _releaseFile(appId, runtimeId);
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
    if (release.appId != appId || release.runtimeId != runtimeId) {
      throw const FormatException('Cached release key does not match content.');
    }
    return release;
  }

  @override
  Future<void> write(MiniAppRelease release) async {
    await rootDirectory.create(recursive: true);
    final destination = _releaseFile(release.appId, release.runtimeId);
    final temporary = File(
      '${destination.path}.part-${pid}-${DateTime.now().microsecondsSinceEpoch}-'
      '${_random.nextInt(1 << 32)}',
    );
    final content = jsonEncode(<String, Object?>{
      'appId': release.appId,
      'version': release.version,
      'buildId': release.buildId,
      'runtimeId': release.runtimeId,
      'packageUri': release.packageUri.toString(),
      'packageSha256': release.packageSha256,
      'packageSize': release.packageSize,
    });
    try {
      await temporary.writeAsString(content, flush: true);
      await temporary.rename(destination.path);
    } finally {
      if (await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  File _releaseFile(String appId, String runtimeId) {
    final keyHash = sha256Hex(utf8.encode('$runtimeId/$appId'));
    return File(path.join(rootDirectory.path, '$keyHash.json'));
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
