import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_runtime/mini_app_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('HTTP catalog and transport resolve the active package', () async {
    final packageBytes = Uint8List.fromList(<int>[1, 3, 3, 7]);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/releases/hello.json') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'appId': 'hello',
            'active': <String, Object?>{
              'version': '1.0.0',
              'buildId': 'mvp.1',
              'runtimeId': 'ios-simulator-debug-ddm-mvp-v1',
              'packageUrl': '../packages/hello-1.0.0.fmp',
              'packageSha256': 'known-package-sha256',
              'packageSize': packageBytes.length,
            },
          }),
        );
      } else if (request.uri.path == '/packages/hello-1.0.0.fmp') {
        request.response.add(packageBytes);
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final baseUri = Uri.parse('http://127.0.0.1:${server.port}/');

    final release = await HttpMiniAppReleaseCatalog(baseUri)
        .resolve('hello', 'ios-simulator-debug-ddm-mvp-v1');
    final downloaded = await HttpMiniAppArtifactTransport().download(
      release.packageUri,
    );

    expect(release.version, '1.0.0');
    expect(release.packageUri, baseUri.resolve('packages/hello-1.0.0.fmp'));
    expect(downloaded, packageBytes);
  });
}
