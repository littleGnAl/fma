import 'dart:convert';
import 'dart:io';

import 'package:mini_app_protocol/mini_app_protocol.dart';

Future<void> main(List<String> arguments) async {
  final options = _ServerOptions.parse(arguments);
  final versionsFile = File(
    '${options.repository.path}/releases/hello.versions.json',
  );
  if (!versionsFile.existsSync()) {
    stderr.writeln('error: release catalog not found: ${versionsFile.path}');
    exitCode = 1;
    return;
  }
  final Object? decoded = jsonDecode(versionsFile.readAsStringSync());
  if (decoded is! Map<String, Object?> ||
      decoded['schemaVersion'] != 1 ||
      decoded['appId'] != 'hello' ||
      decoded['initialActiveVersion'] is! String ||
      decoded['releases'] is! Map<String, Object?>) {
    stderr.writeln('error: invalid hello.versions.json');
    exitCode = 1;
    return;
  }
  final releases = (decoded['releases']! as Map<String, Object?>).map((
    version,
    value,
  ) {
    if (value is! Map<String, Object?>) {
      throw FormatException('release $version must be an object');
    }
    return MapEntry(version, value);
  });
  var activeVersion = decoded['initialActiveVersion']! as String;
  if (!releases.containsKey(activeVersion)) {
    throw FormatException('initial release $activeVersion is not declared');
  }

  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    options.port,
  );
  stdout.writeln('READY http://127.0.0.1:${server.port}/');

  await for (final request in server) {
    try {
      if (request.method == 'GET' && request.uri.path == '/health') {
        request.response.write('ok');
      } else if (request.method == 'GET' &&
          request.uri.path == '/releases/hello.json') {
        request.response.headers
          ..contentType = ContentType.json
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        request.response.write(
          canonicalJsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'appId': 'hello',
            'active': releases[activeVersion],
          }),
        );
      } else if (request.method == 'POST' &&
          request.uri.path == '/_admin/hello/active') {
        await request.drain<void>();
        final requestedVersion = request.uri.queryParameters['version'];
        if (requestedVersion == null ||
            !releases.containsKey(requestedVersion)) {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write('unknown version');
        } else {
          activeVersion = requestedVersion;
          request.response.headers
            ..contentType = ContentType.json
            ..set(HttpHeaders.cacheControlHeader, 'no-store');
          request.response.write(
            canonicalJsonEncode(<String, Object?>{
              'appId': 'hello',
              'activeVersion': activeVersion,
            }),
          );
        }
      } else if (request.method == 'GET' &&
          request.uri.path.startsWith('/packages/')) {
        final fileName = request.uri.path.substring('/packages/'.length);
        final allowedNames = releases.values.map((release) {
          final packageUrl = release['packageUrl'];
          if (packageUrl is! String) {
            throw const FormatException('packageUrl must be a string');
          }
          return Uri.parse(packageUrl).pathSegments.last;
        }).toSet();
        if (fileName.isEmpty ||
            fileName.contains('/') ||
            !allowedNames.contains(fileName)) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          final packageFile = File(
            '${options.repository.path}/packages/$fileName',
          );
          if (!packageFile.existsSync()) {
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.headers
              ..contentType = ContentType.binary
              ..set(
                HttpHeaders.cacheControlHeader,
                'public, max-age=31536000, immutable',
              );
            request.response.contentLength = packageFile.lengthSync();
            await request.response.addStream(packageFile.openRead());
          }
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
    } on Object catch (error, stackTrace) {
      stderr.writeln('request failed: $error\n$stackTrace');
      request.response.statusCode = HttpStatus.internalServerError;
    } finally {
      await request.response.close();
    }
  }
}

final class _ServerOptions {
  const _ServerOptions({required this.repository, required this.port});

  factory _ServerOptions.parse(List<String> arguments) {
    Directory? repository;
    var port = 8088;
    for (var index = 0; index < arguments.length; index += 1) {
      switch (arguments[index]) {
        case '--repository':
          if (index + 1 >= arguments.length) {
            throw const FormatException('--repository requires a path');
          }
          repository = Directory(arguments[++index]).absolute;
        case '--port':
          if (index + 1 >= arguments.length) {
            throw const FormatException('--port requires a number');
          }
          port = int.parse(arguments[++index]);
        default:
          throw FormatException('unknown argument: ${arguments[index]}');
      }
    }
    if (repository == null || !repository.existsSync()) {
      throw const FormatException('a valid --repository path is required');
    }
    if (port < 1 || port > 65535) {
      throw const FormatException('--port must be between 1 and 65535');
    }
    return _ServerOptions(repository: repository, port: port);
  }

  final Directory repository;
  final int port;
}
