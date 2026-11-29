import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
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
          jsonEncode(
            MiniAppReleaseMetadata(
              appId: 'hello',
              active: MiniAppPackageMetadata(
                version: '1.0.0',
                buildId: 'mvp.1',
                runtimeId: 'ios-simulator-debug-ddm-mvp-v1',
                packageUrl: '../packages/hello-1.0.0.fma',
                packageSha256: 'known-package-sha256',
                packageSize: packageBytes.length,
              ),
            ).toJson(),
          ),
        );
      } else if (request.uri.path == '/packages/hello-1.0.0.fma') {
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
    expect(release.packageUri, baseUri.resolve('packages/hello-1.0.0.fma'));
    expect(downloaded, packageBytes);
  });

  test(
    'HTTP catalog rejects metadata for another App and invalid package size',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var appId = 'other';
      var size = 42;
      server.listen((request) async {
        request.response.write(
          jsonEncode(
            MiniAppReleaseMetadata(
              appId: appId,
              active: MiniAppPackageMetadata(
                version: '1.0.0',
                buildId: 'build',
                runtimeId: 'runtime',
                packageUrl: '../packages/hello.fma',
                packageSha256: 'hash',
                packageSize: size,
              ),
            ).toJson(),
          ),
        );
        await request.response.close();
      });
      final catalog = HttpMiniAppReleaseCatalog(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      await expectLater(
        catalog.resolve('hello', 'runtime'),
        throwsFormatException,
      );
      appId = 'hello';
      size = -1;
      await expectLater(
        catalog.resolve('hello', 'runtime'),
        throwsFormatException,
      );
    },
  );
}
