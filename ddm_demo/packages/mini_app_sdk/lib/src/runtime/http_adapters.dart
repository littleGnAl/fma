import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'contracts.dart';
import 'errors.dart';
import 'package_manager.dart';
import 'release.dart';

final class HttpMiniAppReleaseCatalog implements MiniAppReleaseCatalog {
  HttpMiniAppReleaseCatalog(
    this.baseUri, {
    this.timeout = const Duration(seconds: 10),
  });

  static const _maximumMetadataBytes = 1024 * 1024;

  final Uri baseUri;
  final Duration timeout;

  @override
  Future<void> promote(MiniAppRelease release) async {}

  @override
  Future<MiniAppRelease> resolve(String appId, String runtimeId) async {
    final metadataUri = baseUri.resolve(
      'releases/${Uri.encodeComponent(appId)}.json',
    );
    final Uint8List bytes;
    try {
      bytes = await _httpGet(
        metadataUri,
        maximumBytes: _maximumMetadataBytes,
        accept: ContentType.json.mimeType,
        timeout: timeout,
      );
    } on _HttpStatusException catch (error) {
      if (error.statusCode != HttpStatus.notFound) rethrow;
      throw MiniAppException(
        code: MiniAppErrorCode.releaseNotFound,
        message: 'No release found for $appId.',
        cause: error,
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on Object catch (error) {
      throw FormatException('Invalid release metadata JSON: $error');
    }
    if (decoded is! Map<String, Object?> ||
        decoded['schemaVersion'] != 1 ||
        decoded['appId'] != appId ||
        decoded['active'] is! Map<String, Object?>) {
      throw const FormatException('Invalid release metadata document.');
    }
    final active = decoded['active']! as Map<String, Object?>;
    final release = MiniAppRelease(
      appId: appId,
      version: _requiredString(active, 'version'),
      buildId: _requiredString(active, 'buildId'),
      runtimeId: _requiredString(active, 'runtimeId'),
      packageUri: metadataUri.resolve(_requiredString(active, 'packageUrl')),
      packageSha256: _requiredString(active, 'packageSha256'),
      packageSize: _requiredInt(active, 'packageSize'),
    );
    if (release.runtimeId != runtimeId) {
      throw MiniAppException(
        code: MiniAppErrorCode.incompatibleRuntime,
        message:
            'Active release targets ${release.runtimeId}, expected $runtimeId.',
      );
    }
    return release;
  }
}

final class HttpMiniAppArtifactTransport implements MiniAppArtifactTransport {
  HttpMiniAppArtifactTransport({
    this.maximumPackageBytes = 64 * 1024 * 1024,
    this.timeout = const Duration(seconds: 30),
  });

  final int maximumPackageBytes;
  final Duration timeout;

  @override
  Future<Uint8List> download(Uri uri) => _httpGet(
    uri,
    maximumBytes: maximumPackageBytes,
    accept: 'application/octet-stream',
    timeout: timeout,
  );
}

Future<Uint8List> _httpGet(
  Uri uri, {
  required int maximumBytes,
  required String accept,
  required Duration timeout,
}) async {
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    throw ArgumentError.value(uri, 'uri', 'Only HTTP(S) URLs are supported.');
  }
  final client = HttpClient();
  client.connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.acceptHeader, accept);
    final response = await request.close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>().timeout(timeout);
      throw _HttpStatusException(response.statusCode, uri);
    }
    if (response.contentLength > maximumBytes) {
      await response.drain<void>().timeout(timeout);
      throw HttpException('Response exceeds $maximumBytes bytes.', uri: uri);
    }
    final builder = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in response.timeout(timeout)) {
      length += chunk.length;
      if (length > maximumBytes) {
        throw HttpException('Response exceeds $maximumBytes bytes.', uri: uri);
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  } finally {
    client.close(force: true);
  }
}

final class _HttpStatusException extends HttpException {
  _HttpStatusException(this.statusCode, Uri uri)
    : super('GET $uri returned HTTP $statusCode.', uri: uri);
  final int statusCode;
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
