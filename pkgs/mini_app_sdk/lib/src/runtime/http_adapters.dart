import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

import 'contracts.dart';
import 'errors.dart';
import 'package_manager.dart';
import 'release.dart';

/// Resolves published releases from `releases/<appId>.json` over HTTP(S).
///
/// Each request creates an HTTP client and closes it when finished. Wrap this
/// catalog in a caching catalog to fall back to a locally healthy release.
final class HttpMiniAppReleaseCatalog implements MiniAppReleaseCatalog {
  /// Uses [baseUri] as the directory containing `releases/`.
  ///
  /// Include a trailing slash when [baseUri] contains a directory path. [timeout]
  /// applies separately to each request phase and between response chunks.
  HttpMiniAppReleaseCatalog(
    this.baseUri, {
    this.timeout = const Duration(seconds: 10),
  });

  static const _maximumMetadataBytes = 1024 * 1024;

  /// The base URI for release metadata URLs.
  final Uri baseUri;

  /// Timeout per request phase and between response chunks.
  final Duration timeout;

  /// Does nothing. This catalog stores no health records and leaves the server's
  /// published release unchanged.
  @override
  Future<void> promote(MiniAppRelease release) async {}

  /// Fetches the published release and checks its App and runtime identifiers.
  ///
  /// Metadata is limited to 1 MiB. Relative package URLs resolve against the
  /// metadata document URL. Throws [MiniAppException] with
  /// [MiniAppErrorCode.releaseNotFound] for HTTP 404, or
  /// [MiniAppErrorCode.incompatibleRuntime] for a different runtime. Invalid
  /// metadata throws [FormatException]. Other HTTP, I/O, and timeout failures
  /// propagate. Package download and verification happen separately.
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
    final metadata = MiniAppReleaseMetadata.fromJson(decoded);
    if (metadata.appId != appId) {
      throw const FormatException('Invalid release metadata document.');
    }
    final active = metadata.active;
    final release = MiniAppRelease(
      appId: appId,
      version: active.version,
      buildId: active.buildId,
      runtimeId: active.runtimeId,
      packageUri: metadataUri.resolve(active.packageUrl),
      packageSha256: active.packageSha256,
      packageSize: active.packageSize,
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

/// Downloads complete HTTP(S) package archives with a response-size limit.
///
/// Each download creates an HTTP client and closes it when finished.
final class HttpMiniAppArtifactTransport implements MiniAppArtifactTransport {
  /// Limits downloads to [maximumPackageBytes] with the given [timeout].
  ///
  /// Defaults to 64 MiB and 30 seconds per request phase or stream inactivity.
  HttpMiniAppArtifactTransport({
    this.maximumPackageBytes = 64 * 1024 * 1024,
    this.timeout = const Duration(seconds: 30),
  });

  /// Maximum response size in bytes, including streamed responses.
  final int maximumPackageBytes;

  /// Timeout per request phase and between response chunks.
  final Duration timeout;

  /// Returns unverified package bytes from an HTTP 200 response at [uri].
  ///
  /// Throws [ArgumentError] for schemes other than HTTP(S), and [HttpException]
  /// for non-200 responses or responses exceeding [maximumPackageBytes]. Other
  /// I/O and timeout errors propagate.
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
    // This client is closed in finally. Draining a rejected response could
    // turn a known status or size violation into an unrelated timeout.
    if (response.statusCode != HttpStatus.ok) {
      throw _HttpStatusException(response.statusCode, uri);
    }
    if (response.contentLength > maximumBytes) {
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
