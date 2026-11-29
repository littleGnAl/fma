import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:test/test.dart';

void main() {
  test('completed installs persist and replace the previous package', () async {
    final root = await Directory.systemTemp.createTemp('mini_app_store_test.');
    addTearDown(() => root.delete(recursive: true));
    const cacheKey = 'runtime/hello/1.0.0/build/package-hash';
    final firstBytes = Uint8List.fromList(<int>[1, 2, 3]);
    final replacementBytes = Uint8List.fromList(<int>[4, 5, 6, 7]);

    await FileMiniAppPackageStore(root).installAtomically(cacheKey, firstBytes);
    final restartedStore = FileMiniAppPackageStore(root);
    expect(await restartedStore.read(cacheKey), firstBytes);

    await restartedStore.installAtomically(cacheKey, replacementBytes);

    expect(
      await FileMiniAppPackageStore(root).read(cacheKey),
      replacementBytes,
    );
    expect(await root.list().map((entity) => entity.path).toList(), [
      endsWith('.fma'),
    ]);
  });
}
