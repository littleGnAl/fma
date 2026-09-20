import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

import 'release.dart';
import 'errors.dart';
import 'preparation.dart';

abstract interface class MiniAppArtifactTransport {
  Future<Uint8List> download(Uri uri);
}

abstract interface class MiniAppPackageStore {
  Future<Uint8List?> read(String cacheKey);

  Future<void> installAtomically(String cacheKey, Uint8List bytes);
}

final class MiniAppPackageManager {
  MiniAppPackageManager({
    required this.transport,
    required this.store,
    required this.verifier,
  });

  final MiniAppArtifactTransport transport;
  final MiniAppPackageStore store;
  final MiniAppPackageVerifier verifier;
  final _preparations = <String, Preparation<VerifiedMiniAppPackage>>{};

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
