import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'hash.dart';
import 'manifest.dart';
import 'signature.dart';
import 'version.dart';

/// Failure categories reported while verifying an `.fma` package.
enum MiniAppPackageError {
  /// The manifest structure, declarations, or archive paths are invalid.
  invalidManifest,

  /// A digest, signature, ZIP structure, or archive size check failed.
  integrityFailed,

  /// The manifest runtime identifier differs from the expected host runtime.
  incompatibleRuntime,
}

final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

/// A package verification failure with a machine-readable category.
final class MiniAppPackageException implements Exception {
  /// Describes a failure using [code] and a diagnostic [message].
  const MiniAppPackageException(this.code, this.message);

  /// Category callers can use to handle the failure.
  final MiniAppPackageError code;

  /// Human-readable diagnostic; callers should branch on [code] instead.
  final String message;

  @override
  String toString() => 'MiniAppPackageException($code): $message';
}

/// Builds signed ZIP-based `.fma` packages from module and resource bytes.
final class MiniAppPackageBuilder {
  /// Creates a builder using [signer] to authenticate the manifest.
  const MiniAppPackageBuilder({required this.signer});

  /// Signs the exact canonical UTF-8 manifest stored in the archive.
  final ManifestSigner signer;

  /// Builds a signed archive from [manifest] and its payloads.
  ///
  /// [modules] is keyed by logical module name and [assets] by relative resource
  /// path. Their keys must exactly match the corresponding [manifest] maps.
  /// Replaces the supplied hashes and sizes with values calculated from the
  /// payloads, leaving [manifest] unchanged. Resources are stored under `assets/`,
  /// and module paths come from their declarations.
  ///
  /// Throws [ArgumentError] when payload keys differ and [FormatException] for
  /// unsupported manifest/API versions or invalid declarations. It does not
  /// load or inspect the bytecode or enforce the verifier's expansion limits.
  Uint8List build({
    required MiniAppManifest manifest,
    required Map<String, Uint8List> modules,
    required Map<String, Uint8List> assets,
  }) {
    _requireSameKeys('modules', manifest.modules.keys, modules.keys);
    _requireSameKeys('assets', manifest.assets.keys, assets.keys);

    final effectiveManifest = manifest.withPayloadMetadata(
      modules: <String, MiniAppModuleManifest>{
        for (final entry in manifest.modules.entries)
          entry.key: MiniAppModuleManifest(
            file: entry.value.file,
            sha256: sha256Hex(modules[entry.key]!),
            size: modules[entry.key]!.length,
            libraryPrefix: entry.value.libraryPrefix,
          ),
      },
      assets: <String, MiniAppAssetManifest>{
        for (final entry in manifest.assets.entries)
          entry.key: MiniAppAssetManifest(
            sha256: sha256Hex(assets[entry.key]!),
            size: assets[entry.key]!.length,
          ),
      },
    );
    _validateManifest(effectiveManifest);

    final manifestBytes = utf8.encode(
      canonicalJsonEncode(effectiveManifest.toJson()),
    );
    final archive = Archive()
      ..add(ArchiveFile.bytes('manifest.json', manifestBytes))
      ..add(ArchiveFile.bytes('manifest.sig', signer.sign(manifestBytes)));

    final moduleNames = modules.keys.toList()..sort();
    for (final name in moduleNames) {
      archive.add(
        ArchiveFile.bytes(
          effectiveManifest.modules[name]!.file,
          modules[name]!,
        ),
      );
    }
    final assetNames = assets.keys.toList()..sort();
    for (final name in assetNames) {
      archive.add(ArchiveFile.bytes('assets/$name', assets[name]!));
    }

    return ZipEncoder().encodeBytes(archive, modified: DateTime.utc(2020));
  }
}

/// Authenticates package metadata and payloads before the runtime uses them.
final class MiniAppPackageVerifier {
  /// Creates a package verifier using [verifier] and [expectedRuntimeId].
  const MiniAppPackageVerifier({
    required this.verifier,
    required this.expectedRuntimeId,
  });

  /// Authenticates the stored manifest bytes against `manifest.sig`.
  final ManifestVerifier verifier;

  /// Runtime compatibility identifier required of every accepted package.
  final String expectedRuntimeId;

  static const _maximumEntryCount = 1024;
  static const _maximumEntryBytes = 64 * 1024 * 1024;
  static const _maximumExpandedBytes = 128 * 1024 * 1024;
  static const _maximumManifestBytes = 1024 * 1024;
  static const _maximumSignatureBytes = 4096;

  /// Verifies [packageBytes] and returns its manifest and payloads.
  ///
  /// [expectedPackageSha256] is the expected lowercase hexadecimal SHA-256
  /// digest of the entire archive, usually obtained from release metadata.
  /// Checks the archive digest, ZIP integrity and expansion limits, safe and
  /// declared paths, manifest signature and canonical encoding, host API and
  /// runtime compatibility, and payload hashes and sizes.
  ///
  /// Throws [MiniAppPackageException] when a package validation check fails.
  /// This verifies integrity and declared runtime compatibility, but does not
  /// check whether the bytecode can be loaded or executed.
  VerifiedMiniAppPackage verify(
    Uint8List packageBytes, {
    required String expectedPackageSha256,
  }) {
    if (sha256Hex(packageBytes) != expectedPackageSha256) {
      throw const MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Package archive hash does not match release metadata.',
      );
    }

    final Archive archive;
    final decoder = ZipDecoder();
    try {
      archive = decoder.decodeBytes(packageBytes, verify: true);
    } on Object catch (error) {
      throw MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Package is not a valid ZIP archive: $error',
      );
    }

    if (archive.length > _maximumEntryCount ||
        decoder.directory.fileHeaders.length != archive.length) {
      throw const MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Package has too many or duplicate archive entries.',
      );
    }

    final files = <String, Uint8List>{};
    var expandedBytes = 0;
    for (final entry in archive) {
      if (!entry.isFile || !_isSafeArchivePath(entry.name)) {
        throw MiniAppPackageException(
          MiniAppPackageError.invalidManifest,
          'Unsafe package entry: ${entry.name}',
        );
      }
      final entryLimit = switch (entry.name) {
        'manifest.json' => _maximumManifestBytes,
        'manifest.sig' => _maximumSignatureBytes,
        _ => _maximumEntryBytes,
      };
      expandedBytes += entry.size;
      if (entry.size < 0 ||
          entry.size > entryLimit ||
          expandedBytes > _maximumExpandedBytes) {
        throw MiniAppPackageException(
          MiniAppPackageError.integrityFailed,
          'Package entry exceeds expansion limits: ${entry.name}',
        );
      }
      final bytes = entry.readBytes();
      if (bytes == null) {
        throw MiniAppPackageException(
          MiniAppPackageError.integrityFailed,
          'Unable to read package entry: ${entry.name}',
        );
      }
      files[entry.name] = bytes;
    }

    final manifestBytes = files['manifest.json'];
    final signature = files['manifest.sig'];
    if (manifestBytes == null || signature == null) {
      throw const MiniAppPackageException(
        MiniAppPackageError.invalidManifest,
        'manifest.json and manifest.sig are required.',
      );
    }
    if (!verifier.verify(manifestBytes, signature)) {
      throw const MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Manifest signature is invalid.',
      );
    }

    final MiniAppManifest manifest;
    try {
      final decoded = jsonDecode(utf8.decode(manifestBytes));
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('manifest root must be an object.');
      }
      manifest = MiniAppManifest.fromJson(decoded);
      if (canonicalJsonEncode(manifest.toJson()) !=
          utf8.decode(manifestBytes)) {
        throw const FormatException('manifest must use canonical JSON.');
      }
      _validateManifest(manifest);
    } on Object catch (error) {
      throw MiniAppPackageException(
        MiniAppPackageError.invalidManifest,
        'Invalid manifest: $error',
      );
    }

    if (manifest.runtimeId != expectedRuntimeId) {
      throw MiniAppPackageException(
        MiniAppPackageError.incompatibleRuntime,
        'Package runtime ${manifest.runtimeId} does not match '
        '$expectedRuntimeId.',
      );
    }

    final modules = <String, Uint8List>{};
    for (final entry in manifest.modules.entries) {
      final bytes = files.remove(entry.value.file);
      if (bytes == null ||
          bytes.length != entry.value.size ||
          sha256Hex(bytes) != entry.value.sha256) {
        throw MiniAppPackageException(
          MiniAppPackageError.integrityFailed,
          'Module payload failed verification: ${entry.key}',
        );
      }
      modules[entry.key] = bytes;
    }

    final assets = <String, Uint8List>{};
    for (final entry in manifest.assets.entries) {
      final bytes = files.remove('assets/${entry.key}');
      if (bytes == null ||
          bytes.length != entry.value.size ||
          sha256Hex(bytes) != entry.value.sha256) {
        throw MiniAppPackageException(
          MiniAppPackageError.integrityFailed,
          'Asset payload failed verification: ${entry.key}',
        );
      }
      assets[entry.key] = bytes;
    }
    files
      ..remove('manifest.json')
      ..remove('manifest.sig');
    if (files.isNotEmpty) {
      throw MiniAppPackageException(
        MiniAppPackageError.invalidManifest,
        'Package contains undeclared entries: ${files.keys.join(', ')}',
      );
    }

    return VerifiedMiniAppPackage._(
      manifest: manifest,
      packageSha256: expectedPackageSha256,
      modules: modules,
      assets: assets,
    );
  }
}

/// Package data accepted by [MiniAppPackageVerifier].
///
/// Module and resource accessors return copies to protect the stored payloads
/// from modification.
final class VerifiedMiniAppPackage {
  VerifiedMiniAppPackage._({
    required this.manifest,
    required this.packageSha256,
    required Map<String, Uint8List> modules,
    required Map<String, Uint8List> assets,
  }) : _modules = Map<String, Uint8List>.unmodifiable(modules),
       _assets = Map<String, Uint8List>.unmodifiable(assets);

  /// Manifest whose signature, declarations, and compatibility were verified.
  final MiniAppManifest manifest;

  /// Verified lowercase hexadecimal SHA-256 digest of the complete archive.
  final String packageSha256;
  final Map<String, Uint8List> _modules;
  final Map<String, Uint8List> _assets;

  /// Returns a fresh copy of the module bytes for logical [name].
  ///
  /// [name] is a key in [MiniAppManifest.modules], not an archive path. Throws
  /// [ArgumentError] if the module was not declared.
  Uint8List moduleBytes(String name) {
    final bytes = _modules[name];
    if (bytes == null) {
      throw ArgumentError.value(name, 'name', 'Unknown module.');
    }
    return Uint8List.fromList(bytes);
  }

  /// Returns a fresh copy of the resource bytes at relative [path].
  ///
  /// [path] is a key in [MiniAppManifest.assets], without the archive's
  /// `assets/` prefix. Throws [ArgumentError] if the resource was not declared.
  Uint8List assetBytes(String path) {
    final bytes = _assets[path];
    if (bytes == null) {
      throw ArgumentError.value(path, 'path', 'Unknown asset.');
    }
    return Uint8List.fromList(bytes);
  }
}

void _requireSameKeys(
  String label,
  Iterable<String> declared,
  Iterable<String> supplied,
) {
  final declaredSet = declared.toSet();
  final suppliedSet = supplied.toSet();
  if (declaredSet.length != suppliedSet.length ||
      !declaredSet.containsAll(suppliedSet)) {
    throw ArgumentError('$label payloads must exactly match the manifest.');
  }
}

void _validateManifest(MiniAppManifest manifest) {
  if (manifest.schemaVersion != 2 ||
      manifest.hostApiVersion != miniAppHostApiVersion ||
      manifest.appId.isEmpty ||
      manifest.version.isEmpty ||
      manifest.buildId.isEmpty ||
      manifest.runtimeId.isEmpty ||
      manifest.modules.isEmpty) {
    throw const FormatException('Manifest header is invalid.');
  }
  final payloadPaths = <String>{};
  for (final module in manifest.modules.values) {
    if (!_isSafeArchivePath(module.file) ||
        !module.file.startsWith('modules/') ||
        !_sha256Pattern.hasMatch(module.sha256) ||
        module.size < 0 ||
        module.libraryPrefix.isEmpty ||
        !payloadPaths.add(module.file)) {
      throw FormatException('Invalid module declaration: ${module.file}');
    }
  }
  for (final entry in manifest.assets.entries) {
    final packagePath = 'assets/${entry.key}';
    if (!_isSafeArchivePath(entry.key) ||
        !_sha256Pattern.hasMatch(entry.value.sha256) ||
        entry.value.size < 0 ||
        !payloadPaths.add(packagePath)) {
      throw FormatException('Invalid asset declaration: ${entry.key}');
    }
  }
}

bool _isSafeArchivePath(String value) {
  if (value.isEmpty ||
      value.startsWith('/') ||
      value.startsWith('\\') ||
      value.contains('\\')) {
    return false;
  }
  return !value
      .split('/')
      .any((segment) => segment.isEmpty || segment == '.' || segment == '..');
}
