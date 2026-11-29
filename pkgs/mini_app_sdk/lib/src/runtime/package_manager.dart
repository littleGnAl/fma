import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

import 'release.dart';
import 'errors.dart';
import 'preparation.dart';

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

/// Downloads, verifies, and caches package archives before the runtime loads code.
///
/// Concurrent [prepare] calls for the same release cache key share one operation.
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
  final _preparations = <String, Preparation<VerifiedMiniAppPackage>>{};

  /// Returns a verified package for [release], installing it if downloaded.
  ///
  /// A cache hit is verified again against [release]'s package hash. A cache
  /// miss downloads the archive, checks its size and hash, verifies it, and
  /// atomically installs it. Invalid cached bytes fail preparation without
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
    final preparation = _preparations.putIfAbsent(
      release.cacheKey,
      () => Preparation((update) => _prepare(release, update)),
    );
    return preparation.observe(onStage).whenComplete(() {
      if (identical(_preparations[release.cacheKey], preparation)) {
        _preparations.remove(release.cacheKey);
      }
    });
  }

  Future<VerifiedMiniAppPackage> _prepare(
    MiniAppRelease release,
    void Function(MiniAppPreparationStage) onStage,
  ) async {
    final installedBytes = await store.read(release.cacheKey);
    if (installedBytes != null) {
      onStage(MiniAppPreparationStage.verifying);
      return verifier.verify(
        installedBytes,
        expectedPackageSha256: release.packageSha256,
      );
    }

    onStage(MiniAppPreparationStage.downloading);
    final downloadedBytes = await transport.download(release.packageUri);
    onStage(MiniAppPreparationStage.verifying);
    if (downloadedBytes.length != release.packageSize) {
      throw MiniAppPackageException(
        MiniAppPackageError.integrityFailed,
        'Downloaded package size ${downloadedBytes.length} does not match '
        '${release.packageSize}.',
      );
    }
    final verified = verifier.verify(
      downloadedBytes,
      expectedPackageSha256: release.packageSha256,
    );
    onStage(MiniAppPreparationStage.installing);
    try {
      await store.installAtomically(release.cacheKey, downloadedBytes);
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
