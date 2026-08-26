import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';

import 'release.dart';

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
  final Map<String, Future<VerifiedMiniAppPackage>> _preparations =
      <String, Future<VerifiedMiniAppPackage>>{};

  Future<VerifiedMiniAppPackage> prepare(MiniAppRelease release) {
    final preparation = _preparations.putIfAbsent(
      release.cacheKey,
      () => _prepare(release),
    );
    return preparation.whenComplete(() {
      if (identical(_preparations[release.cacheKey], preparation)) {
        _preparations.remove(release.cacheKey);
      }
    });
  }

  Future<VerifiedMiniAppPackage> _prepare(MiniAppRelease release) async {
    final installedBytes = await store.read(release.cacheKey);
    if (installedBytes != null) {
      return verifier.verify(
        installedBytes,
        expectedPackageSha256: release.packageSha256,
      );
    }

    final downloadedBytes = await transport.download(release.packageUri);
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
    await store.installAtomically(release.cacheKey, downloadedBytes);
    return verified;
  }
}
