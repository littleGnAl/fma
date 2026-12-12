import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

import 'errors.dart';
import 'preparation.dart';
import 'release.dart';

/// Retrieves complete package archives from their release locations.
abstract interface class MiniAppArtifactTransport {
  /// Downloads the complete archive at [uri].
  ///
  /// The package manager verifies the returned bytes. Transport failures complete
  /// the future with an error.
  Future<Uint8List> download(Uri uri);
}

/// Stores complete package archives under their opaque release cache keys.
abstract interface class MiniAppPackageStore {
  /// Returns stored archive bytes for [cacheKey], or `null` when absent.
  ///
  /// Callers must verify the returned bytes before using them.
  Future<Uint8List?> read(String cacheKey);

  /// Installs complete [bytes] under [cacheKey] without exposing partial files.
  ///
  /// Readers must see either an existing complete archive or the new archive.
  /// The caller supplies already verified bytes.
  Future<void> installAtomically(String cacheKey, Uint8List bytes);
}

// Keep individual fields distinct even if a custom catalog uses identifiers
// containing the separator of the on-disk cache key.
typedef _PreparationKey = ({
  String appId,
  String version,
  String buildId,
  String runtimeId,
  String hash,
  int size,
});

/// Downloads, verifies, and caches package archives before the runtime loads code.
///
/// Concurrent [prepare] calls with the same release identity, hash, and size
/// share one operation.
final class MiniAppPackageManager {
  /// Uses [transport] to download archives, [store] to cache them, and [verifier]
  /// to check them.
  MiniAppPackageManager({
    required this.transport,
    required this.store,
    required this.verifier,
  });

  /// Fetches package bytes when the requested archive is not in [store].
  final MiniAppArtifactTransport transport;

  /// Stores complete archives; cached bytes are verified again on preparation.
  final MiniAppPackageStore store;

  /// Checks the package format, signatures, hashes, and runtime compatibility.
  final MiniAppPackageVerifier verifier;
  final _preparations =
      <_PreparationKey, Preparation<VerifiedMiniAppPackage>>{};

  /// Returns a verified package for [release], installing it if downloaded.
  ///
  /// Both cached and downloaded archives must match [release]'s size, hash,
  /// and signed App, version, build, and runtime identifiers. Only matching
  /// downloads are installed. Invalid cached bytes fail preparation without
  /// triggering a download.
  ///
  /// [onStage] receives the current stage immediately and each stage change.
  /// Cached packages skip download and install. The callback should not throw.
  /// Bytecode loading and App creation happen separately.
  ///
  /// Verification failures propagate as [MiniAppPackageException]. Store
  /// installation failures are wrapped in [MiniAppException] with
  /// [MiniAppErrorCode.installFailed]; read and transport failures propagate.
  Future<VerifiedMiniAppPackage> prepare(
    MiniAppRelease release, {
    void Function(MiniAppPreparationStage)? onStage,
  }) {
    // The on-disk key omits size. A conflicting size must get its own check
    // even if another caller is already verifying the same archive.
    final key = (
      appId: release.appId,
      version: release.version,
      buildId: release.buildId,
      runtimeId: release.runtimeId,
      hash: release.packageSha256,
      size: release.packageSize,
    );
    final preparation = _preparations.putIfAbsent(
      key,
      () => Preparation((update) => _prepare(release, update)),
    );
    return preparation.observe(onStage).whenComplete(() {
      if (identical(_preparations[key], preparation)) {
        _preparations.remove(key);
      }
    });
  }

  Future<VerifiedMiniAppPackage> _prepare(
    MiniAppRelease release,
    void Function(MiniAppPreparationStage) onStage,
  ) async {
    final cached = await store.read(release.cacheKey);
    if (cached == null) {
      onStage(MiniAppPreparationStage.downloading);
    }
    final bytes = cached ?? await transport.download(release.packageUri);
    onStage(MiniAppPreparationStage.verifying);
    if (bytes.length != release.packageSize) {
      throw MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Package size ${bytes.length} does not match '
        '${release.packageSize}.',
      );
    }
    final verified = verifier.verify(
      bytes,
      expectedPackageSha256: release.packageSha256,
    );
    final manifest = verified.manifest;
    if (manifest.appId != release.appId ||
        manifest.version != release.version ||
        manifest.buildId != release.buildId ||
        manifest.runtimeId != release.runtimeId) {
      throw const MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Signed package does not match the release.',
      );
    }
    if (cached != null) return verified;

    onStage(MiniAppPreparationStage.installing);
    try {
      await store.installAtomically(release.cacheKey, bytes);
    } on Object catch (error) {
      throw MiniAppException(
        code: MiniAppErrorCode.installFailed,
        message: 'Failed to install mini-app package.',
        cause: error,
      );
    }
    return verified;
  }
}
