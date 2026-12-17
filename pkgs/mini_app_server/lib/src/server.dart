import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as p;

Future<void> serveRepository(
  Directory repository,
  int port,
  StringSink log,
) async {
  final releasesDirectory = Directory(p.join(repository.path, 'releases'));
  if (!releasesDirectory.existsSync()) {
    throw const FormatException('Repository releases directory is missing.');
  }
  final catalogs = <String, _Catalog>{};
  for (final file in releasesDirectory.listSync().whereType<File>()) {
    if (!file.path.endsWith('.versions.json')) continue;
    final catalog = _Catalog(
      MiniAppVersionCatalog.fromJson(jsonDecode(file.readAsStringSync())),
    );
    if (catalogs.containsKey(catalog.appId)) {
      throw const FormatException('Duplicate app catalog.');
    }
    catalogs[catalog.appId] = catalog;
  }
  if (catalogs.isEmpty) {
    throw const FormatException('Repository contains no mini-app catalogs.');
  }
  final allowedPackages = catalogs.values
      .expand((catalog) => catalog.packageNames)
      .toSet();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  log.writeln('READY http://127.0.0.1:${server.port}/');
  Future<void> handleRequest(HttpRequest request) async {
    try {
      final segments = request.uri.pathSegments;
      if (request.method == 'GET' && request.uri.path == '/health') {
        request.response.write('ok');
      } else if (request.method == 'GET' &&
          segments.length == 2 &&
          segments.first == 'releases' &&
          segments.last.endsWith('.json')) {
        final appId = segments.last.substring(0, segments.last.length - 5);
        final catalog = catalogs[appId];
        if (catalog == null || catalog.activeVersion == null) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          _json(
            request,
            MiniAppReleaseMetadata(
              appId: appId,
              active: catalog.releases[catalog.activeVersion]!,
            ).toJson(),
          );
        }
      } else if (request.method == 'POST' &&
          segments.length == 3 &&
          segments.first == '_admin' &&
          segments.last == 'active') {
        await request.drain<void>();
        final catalog = catalogs[segments[1]];
        final version = request.uri.queryParameters['version'];
        if (catalog == null) {
          request.response.statusCode = HttpStatus.notFound;
        } else if (!catalog.releases.containsKey(version)) {
          request.response.statusCode = HttpStatus.badRequest;
        } else {
          catalog.activeVersion = version!;
          _json(request, {'appId': catalog.appId, 'activeVersion': version});
        }
      } else if (request.method == 'GET' &&
          segments.length == 2 &&
          segments.first == 'packages' &&
          allowedPackages.contains(segments.last)) {
        final file = File(p.join(repository.path, 'packages', segments.last));
        if (!file.existsSync() ||
            !p.isWithin(
              repository.resolveSymbolicLinksSync(),
              file.resolveSymbolicLinksSync(),
            )) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          request.response.headers
            ..contentType = ContentType.binary
            ..set(
              HttpHeaders.cacheControlHeader,
              'public, max-age=31536000, immutable',
            );
          request.response.contentLength = file.lengthSync();
          await request.response.addStream(file.openRead());
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
    } on Object catch (error) {
      log.writeln('Request failed: $error');
      request.response.statusCode = HttpStatus.internalServerError;
    } finally {
      await request.response.close();
    }
  }

  // A slow upload or package download must not stall other clients. Each
  // publication changes the in-memory selection synchronously after the body
  // has been received.
  await for (final request in server) {
    unawaited(
      handleRequest(request).catchError((Object error) {
        // A disconnected client may also prevent writing or closing a response.
        log.writeln('Response failed: $error');
      }),
    );
  }
}

void _json(HttpRequest request, Map<String, Object?> value) {
  request.response.headers
    ..contentType = ContentType.json
    ..set(HttpHeaders.cacheControlHeader, 'no-store');
  request.response.write(canonicalJsonEncode(value));
}

final class _Catalog {
  _Catalog(this.catalog) {
    for (final release in releases.values) {
      final uri = Uri.parse(release.packageUrl);
      final name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
      if (name.isEmpty ||
          uri.toString() != '../packages/$name' ||
          name.contains('/') ||
          name.contains('\\') ||
          name == '.' ||
          name == '..') {
        throw const FormatException('Unsafe package URL in catalog.');
      }
      packageNames.add(name);
    }
  }

  final MiniAppVersionCatalog catalog;
  String get appId => catalog.appId;
  Map<String, MiniAppPackageMetadata> get releases => catalog.releases;
  String? activeVersion;
  final packageNames = <String>{};
}
