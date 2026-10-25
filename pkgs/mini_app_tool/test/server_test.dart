import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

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
        final metadata = jsonDecode(release.body) as Map;
        expect(metadata['appId'], 'forecast');
        expect((metadata['active'] as Map)['version'], version);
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
        ((jsonDecode(unchanged.body) as Map)['active'] as Map)['version'],
        '1.0.0',
      );
      final package = await _request(
        client,
        server.baseUri,
        'packages/forecast-2.0.0.fmp',
      );
      expect(package.status, 200);
      expect(package.body, 'package 2.0.0');
    },
  );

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

void _writeRepository(Directory directory, {String? legacyInitialVersion}) {
  Directory.fromUri(directory.uri.resolve('releases/')).createSync();
  Directory.fromUri(directory.uri.resolve('packages/')).createSync();
  for (final version in ['1.0.0', '2.0.0']) {
    File.fromUri(directory.uri.resolve('packages/forecast-$version.fmp'))
        .writeAsStringSync('package $version');
  }
  File.fromUri(directory.uri.resolve('releases/forecast.versions.json'))
      .writeAsStringSync(
        jsonEncode({
          'schemaVersion': 1,
          'appId': 'forecast',
          if (legacyInitialVersion != null)
            'initialActiveVersion': legacyInitialVersion,
          'releases': {
            for (final version in ['1.0.0', '2.0.0'])
              version: {
                'version': version,
                'buildId': 'test.$version',
                'runtimeId': 'test-runtime',
                'packageUrl': '../packages/forecast-$version.fmp',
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
    Uri.parse('package:mini_app_tool/mini_app_tool.dart'),
  );
  final process = await Process.start(Platform.resolvedExecutable, [
    library!.resolve('../bin/mini_app_tool.dart').toFilePath(),
    'serve',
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
    if (!ready.isCompleted)
      ready.completeError(StateError('Server exited with $code: $errors'));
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

Future<({int status, String body})> _request(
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
  );
}
