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
  if (!releasesDirectory.existsSync())
    throw const FormatException('Repository releases directory is missing.');
  final catalogs = <String, _Catalog>{};
  for (final file in releasesDirectory.listSync().whereType<File>()) {
    if (!file.path.endsWith('.versions.json')) continue;
    final catalog = _Catalog(jsonDecode(file.readAsStringSync()));
    if (catalogs.containsKey(catalog.appId))
      throw const FormatException('Duplicate app catalog.');
    catalogs[catalog.appId] = catalog;
  }
  if (catalogs.isEmpty)
    throw const FormatException('Repository contains no mini-app catalogs.');
  final allowedPackages = catalogs.values
      .expand((catalog) => catalog.packageNames)
      .toSet();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  log.writeln('READY http://127.0.0.1:${server.port}/');
  await for (final request in server) {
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
        if (catalog == null) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          _json(request, {
            'schemaVersion': 1,
            'appId': appId,
            'active': catalog.releases[catalog.activeVersion],
          });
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
}

void _json(HttpRequest request, Map<String, Object?> value) {
  request.response.headers
    ..contentType = ContentType.json
    ..set(HttpHeaders.cacheControlHeader, 'no-store');
  request.response.write(canonicalJsonEncode(value));
}

final class _Catalog {
  _Catalog(Object? value) {
    if (value is! Map<String, Object?> ||
        value['schemaVersion'] != 1 ||
        value['appId'] is! String ||
        value['initialActiveVersion'] is! String ||
        value['releases'] is! Map<String, Object?>) {
      throw const FormatException('Invalid release catalog.');
    }
    appId = value['appId']! as String;
    activeVersion = value['initialActiveVersion']! as String;
    releases = (value['releases']! as Map<String, Object?>).map((
      version,
      item,
    ) {
      if (item is! Map<String, Object?> || item['packageUrl'] is! String) {
        throw const FormatException('Invalid release.');
      }
      final uri = Uri.parse(item['packageUrl']! as String);
      final name = uri.pathSegments.last;
      if (uri.toString() != '../packages/$name' ||
          name.contains('/') ||
          name.contains('\\') ||
          name == '.' ||
          name == '..') {
        throw const FormatException('Unsafe package URL in catalog.');
      }
      packageNames.add(name);
      return MapEntry(version, item);
    });
    if (!releases.containsKey(activeVersion))
      throw const FormatException('Initial release is missing.');
  }
  late final String appId;
  late String activeVersion;
  late final Map<String, Map<String, Object?>> releases;
  final packageNames = <String>{};
}
