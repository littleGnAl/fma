import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as path;

import 'atomic_file_io.dart';
import 'package_manager.dart';

final class FileMiniAppPackageStore implements MiniAppPackageStore {
  FileMiniAppPackageStore(this.rootDirectory);

  final Directory rootDirectory;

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
    await writeBytesAtomically(_packageFile(cacheKey), bytes);
  }

  File _packageFile(String cacheKey) {
    final fileName = '${sha256Hex(utf8.encode(cacheKey))}.fmp';
    return File(path.join(rootDirectory.path, fileName));
  }
}
