import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as path;

import 'package_manager.dart';

final class FileMiniAppPackageStore implements MiniAppPackageStore {
  FileMiniAppPackageStore(this.rootDirectory);

  final Directory rootDirectory;
  final Random _random = Random.secure();

  @override
  Future<Uint8List?> read(String cacheKey) async {
    final file = _packageFile(cacheKey);
    if (!await file.exists()) {
      return null;
    }
    return file.readAsBytes();
  }

  @override
  Future<void> installAtomically(String cacheKey, Uint8List bytes) async {
    await rootDirectory.create(recursive: true);
    final destination = _packageFile(cacheKey);
    final temporary = File(
      '${destination.path}.part-${pid}-${DateTime.now().microsecondsSinceEpoch}-'
      '${_random.nextInt(1 << 32)}',
    );
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(destination.path);
    } finally {
      if (await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  File _packageFile(String cacheKey) {
    final fileName = '${sha256Hex(utf8.encode(cacheKey))}.fmp';
    return File(path.join(rootDirectory.path, fileName));
  }
}
