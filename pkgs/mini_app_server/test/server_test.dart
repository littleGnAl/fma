import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_server/mini_app_server.dart';
import 'package:test/test.dart';

void main() {
  late Directory repository;
  late HttpClient client;

  setUp(() {
    repository = Directory.systemTemp.createTempSync('mini-app-server-');
    client = HttpClient();
  });
  tearDown(() {
    client.close(force: true);
    repository.deleteSync(recursive: true);
  });

  test('help describes the standalone server without starting it', () async {
    final output = StringBuffer();
    final code = await runMiniAppServer(['--help'], output: output);
    expect(code, 0);
    expect(output.toString(), contains('mini_app_server [options]'));
    expect(output.toString(), contains('--repository'));
    expect(output.toString(), isNot(contains('READY')));
  });

  test('a repository must be explicitly supplied', () async {
    final errors = StringBuffer();
    expect(await runMiniAppServer([], errors: errors), 1);
    expect(errors.toString(), contains('--repository'));
  });

  for (final arguments in [
    ['serve'],
    ['--port', '-1'],
    ['--port', '65536'],
    ['--port', 'invalid'],
    ['--host', 'host'],
  ]) {
    test('invalid server arguments are rejected: $arguments', () async {
      _writeRepository(repository);
      final output = StringBuffer();
      final errors = StringBuffer();
      final code = await runMiniAppServer(
        ['--repository', repository.path, ...arguments],
        output: output,
        errors: errors,
      );
      expect(code, 1);
      expect(errors.toString(), contains('error:'));
      expect(output.toString(), isNot(contains('READY')));
    });
  }

  test('a repository without version catalogs is rejected', () async {
    Directory.fromUri(repository.uri.resolve('releases/')).createSync();
    final errors = StringBuffer();
    final code = await runMiniAppServer([
      '--repository',
      repository.path,
      '--port',
      '0',
    ], errors: errors);
    expect(code, 1);
    expect(errors.toString(), contains('no mini-app catalogs'));
  });

  for (final packageUrl in [
    '',
    '../outside.fma',
    '../packages/',
    '../packages/%2e%2e',
    '../packages/a%2Fb.fma',
    'https://example.invalid/package.fma',
  ]) {
    test('unsafe catalog package URL is rejected: $packageUrl', () async {
      _writeRepository(repository);
      final file = File.fromUri(
        repository.uri.resolve('releases/forecast.versions.json'),
      );
      final catalog = jsonDecode(file.readAsStringSync()) as Map;
      ((catalog['releases'] as Map)['1.0.0'] as Map)['packageUrl'] = packageUrl;
      file.writeAsStringSync(jsonEncode(catalog));
      final output = StringBuffer();
      final errors = StringBuffer();
      final code = await runMiniAppServer(
        ['--repository', repository.path, '--port', '0'],
        output: output,
        errors: errors,
      );
      expect(code, 1);
      expect(errors.toString(), contains('FormatException'));
      expect(output.toString(), isNot(contains('READY')));
    });
  }

  test(
    'versions remain unpublished until explicitly selected by the server',
    () async {
      _writeRepository(repository);
      final server = await _startServer(repository);
      addTearDown(() => _stopServer(server.process));

      expect((await _request(client, server.baseUri, 'health')).status, 200);
      expect(
        (await _request(
          client,
          server.baseUri,
          'releases/forecast.json',
        )).status,
        404,
      );
      expect(
        (await _request(
          client,
          server.baseUri,
          'releases/unknown.json',
        )).status,
        404,
      );

      final missing = await _request(
        client,
        server.baseUri,
        '_admin/forecast/active?version=9.9.9',
        method: 'POST',
      );
      expect(missing.status, 400);
      expect(
        (await _request(
          client,
          server.baseUri,
          'releases/forecast.json',
        )).status,
        404,
      );

      for (final version in ['2.0.0', '1.0.0']) {
        final publish = await _request(
          client,
          server.baseUri,
          '_admin/forecast/active?version=$version',
          method: 'POST',
        );
        expect(publish.status, 200);
        final release = await _request(
          client,
          server.baseUri,
          'releases/forecast.json',
        );
        expect(release.status, 200);
        expect(release.cacheControl, 'no-store');
        final metadata = MiniAppReleaseMetadata.fromJson(
          jsonDecode(release.body),
        );
        expect(metadata.appId, 'forecast');
        expect(metadata.active.version, version);
        expect(metadata.active.runtimeId, 'test-runtime');
      }

      expect(
        (await _request(
          client,
          server.baseUri,
          '_admin/forecast/active?version=9.9.9',
          method: 'POST',
        )).status,
        400,
      );
      final unchanged = await _request(
        client,
        server.baseUri,
        'releases/forecast.json',
      );
      expect(
        MiniAppReleaseMetadata.fromJson(jsonDecode(unchanged.body))
            .active
            .version,
        '1.0.0',
      );
      final package = await _request(
        client,
        server.baseUri,
        'packages/forecast-2.0.0.fma',
      );
      expect(package.status, 200);
      expect(package.body, 'package 2.0.0');
      expect(package.cacheControl, 'public, max-age=31536000, immutable');
    },
  );

  test('a pending publish request does not block other clients', () async {
    _writeRepository(repository);
    final server = await _startServer(repository);
    addTearDown(() => _stopServer(server.process));

    final publish = await client.postUrl(
      server.baseUri.resolve('_admin/forecast/active?version=1.0.0'),
    );
    publish.contentLength = 2;
    publish.bufferOutput = false;
    publish.add([1]);
    await publish.flush();
    try {
      final health = await _request(
        client,
        server.baseUri,
        'health',
      ).timeout(const Duration(seconds: 3));
      expect(health.status, HttpStatus.ok);
      final pending = await _request(
        client,
        server.baseUri,
        'releases/forecast.json',
      );
      expect(pending.status, HttpStatus.notFound);
    } finally {
      publish.add([2]);
      final response = await publish.close();
      await response.drain<void>();
      expect(response.statusCode, HttpStatus.ok);
    }
  });

  test('publication is independent for each imported App', () async {
    _writeRepository(repository);
    _writeRepository(repository, appId: 'maps');
    final server = await _startServer(repository);
    addTearDown(() => _stopServer(server.process));

    expect(
      (await _request(
        client,
        server.baseUri,
        '_admin/forecast/active?version=1.0.0',
        method: 'POST',
      )).status,
      200,
    );
    expect(
      (await _request(client, server.baseUri, 'releases/maps.json')).status,
      404,
    );
    expect(
      (await _request(
        client,
        server.baseUri,
        '_admin/maps/active?version=2.0.0',
        method: 'POST',
      )).status,
      200,
    );
    for (final entry in {'forecast': '1.0.0', 'maps': '2.0.0'}.entries) {
      final response = await _request(
        client,
        server.baseUri,
        'releases/${entry.key}.json',
      );
      final metadata = MiniAppReleaseMetadata.fromJson(
        jsonDecode(response.body),
      );
      expect(metadata.appId, entry.key);
      expect(metadata.active.version, entry.value);
    }
    expect(
      (await _request(
        client,
        server.baseUri,
        '_admin/unknown/active?version=1.0.0',
        method: 'POST',
      )).status,
      404,
    );
  });

  test('only listed files within the repository can be downloaded', () async {
    _writeRepository(repository);
    File.fromUri(repository.uri.resolve('packages/unlisted.fma'))
        .writeAsStringSync('not published');
    final outside = Directory.systemTemp.createTempSync('mini-app-outside-');
    addTearDown(() => outside.deleteSync(recursive: true));
    final externalFile = File.fromUri(outside.uri.resolve('private.fma'))
      ..writeAsStringSync('outside repository');
    final linkedPackage = File.fromUri(
      repository.uri.resolve('packages/forecast-1.0.0.fma'),
    );
    linkedPackage.deleteSync();
    Link(linkedPackage.path).createSync(externalFile.path);
    final server = await _startServer(repository);
    addTearDown(() => _stopServer(server.process));

    for (final name in ['unlisted.fma', 'forecast-1.0.0.fma']) {
      expect(
        (await _request(client, server.baseUri, 'packages/$name')).status,
        404,
      );
    }
  });

  test(
    'restart does not publish a version or honor an old initial-version field',
    () async {
      _writeRepository(repository, legacyInitialVersion: '1.0.0');
      final first = await _startServer(repository);
      addTearDown(() => _stopServer(first.process));
      expect(
        (await _request(
          client,
          first.baseUri,
          'releases/forecast.json',
        )).status,
        404,
      );
      expect(
        (await _request(
          client,
          first.baseUri,
          '_admin/forecast/active?version=2.0.0',
          method: 'POST',
        )).status,
        200,
      );
      await _stopServer(first.process);

      final restarted = await _startServer(repository);
      addTearDown(() => _stopServer(restarted.process));
      expect(
        (await _request(
          client,
          restarted.baseUri,
          'releases/forecast.json',
        )).status,
        404,
      );
    },
  );
}

void _writeRepository(
  Directory directory, {
  String appId = 'forecast',
  String? legacyInitialVersion,
}) {
  Directory.fromUri(directory.uri.resolve('releases/'))
      .createSync(recursive: true);
  Directory.fromUri(directory.uri.resolve('packages/'))
      .createSync(recursive: true);
  for (final version in ['1.0.0', '2.0.0']) {
    File.fromUri(directory.uri.resolve('packages/$appId-$version.fma'))
        .writeAsStringSync('package $version');
  }
  File.fromUri(directory.uri.resolve('releases/$appId.versions.json'))
      .writeAsStringSync(
        jsonEncode({
          'schemaVersion': 1,
          'appId': appId,
          'initialActiveVersion': ?legacyInitialVersion,
          'releases': {
            for (final version in ['1.0.0', '2.0.0'])
              version: {
                'version': version,
                'buildId': 'test.$version',
                'runtimeId': 'test-runtime',
                'packageUrl': '../packages/$appId-$version.fma',
                'packageSha256': 'test-hash',
                'packageSize': 'package $version'.length,
              },
          },
        }),
      );
}

Future<({Process process, Uri baseUri})> _startServer(
  Directory repository,
) async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:mini_app_server/mini_app_server.dart'),
  );
  final process = await Process.start(Platform.resolvedExecutable, [
    library!.resolve('../bin/mini_app_server.dart').toFilePath(),
    '--repository',
    repository.path,
    '--port',
    '0',
  ]);
  final ready = Completer<Uri>();
  final errors = StringBuffer();
  process.stderr.transform(utf8.decoder).listen(errors.write);
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
      if (line.startsWith('READY ') && !ready.isCompleted) {
        ready.complete(Uri.parse(line.substring('READY '.length)));
      }
    },
  );
  process.exitCode.then((code) {
    if (!ready.isCompleted) {
      ready.completeError(StateError('Server exited with $code: $errors'));
    }
  });
  try {
    return (
      process: process,
      baseUri: await ready.future.timeout(const Duration(seconds: 10)),
    );
  } on Object {
    await _stopServer(process);
    rethrow;
  }
}

Future<void> _stopServer(Process process) async {
  process.kill();
  await process.exitCode.timeout(const Duration(seconds: 5));
}

Future<({int status, String body, String? cacheControl})> _request(
  HttpClient client,
  Uri baseUri,
  String path, {
  String method = 'GET',
}) async {
  final request = await client.openUrl(method, baseUri.resolve(path));
  final response = await request.close();
  return (
    status: response.statusCode,
    body: await utf8.decoder.bind(response).join(),
    cacheControl: response.headers.value(HttpHeaders.cacheControlHeader),
  );
}
