import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:path/path.dart' as path;

import 'atomic_file_io.dart';
import 'package_manager.dart';

/// Stores archives on disk using hashed cache keys as filenames.
///
/// Files live directly under [rootDirectory] with a `.fma` extension. Keys are
/// hashed, so their separators are not interpreted as filesystem paths.
final class FileMiniAppPackageStore implements MiniAppPackageStore {
  /// Stores archives under [rootDirectory], creating it lazily on installation.
  FileMiniAppPackageStore(this.rootDirectory);

  /// The package cache directory. Files remain until removed externally.
  final Directory rootDirectory;

  /// Reads a complete archive, or returns `null` when its file is absent.
  ///
  /// Callers must verify the returned bytes. File I/O failures propagate.
  @override
  Future<Uint8List?> read(String cacheKey) async {
    final file = _packageFile(cacheKey);
    if (!await file.exists()) {
      return null;
    }
    return file.readAsBytes();
  }

  /// Flushes [bytes] to a temporary sibling file, then renames it into place.
  ///
  /// Creates parent directories as needed and cleans up the temporary file.
  /// The caller must verify [bytes] first. File I/O failures propagate.
  @override
  Future<void> installAtomically(String cacheKey, Uint8List bytes) async {
    await writeBytesAtomically(_packageFile(cacheKey), bytes);
  }

  File _packageFile(String cacheKey) {
    final fileName = '${sha256Hex(utf8.encode(cacheKey))}.fma';
    return File(path.join(rootDirectory.path, fileName));
  }
}
