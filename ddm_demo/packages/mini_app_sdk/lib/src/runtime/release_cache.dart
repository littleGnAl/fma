import 'dart:async';
import 'dart:io';

import 'contracts.dart';
import 'release.dart';

abstract interface class MiniAppReleaseStore {
  Future<MiniAppRelease?> read(String appId, String runtimeId);

  Future<MiniAppRelease?> readVersion(String cacheKey);

  Future<void> write(MiniAppRelease release);
}

final class CachingMiniAppReleaseCatalog implements MiniAppReleaseCatalog {
  const CachingMiniAppReleaseCatalog({
    required this.remote,
    required this.store,
  });

  final MiniAppReleaseCatalog remote;
  final MiniAppReleaseStore store;

  Future<MiniAppRelease?> current(String appId, String runtimeId) =>
      store.read(appId, runtimeId);

  @override
  Future<MiniAppRelease> resolve(String appId, String runtimeId) async {
    final MiniAppRelease release;
    try {
      release = await remote.resolve(appId, runtimeId);
    } on IOException catch (error, stackTrace) {
      return _readFallback(appId, runtimeId, error, stackTrace);
    } on TimeoutException catch (error, stackTrace) {
      return _readFallback(appId, runtimeId, error, stackTrace);
    }
    return release;
  }

  @override
  Future<void> promote(MiniAppRelease release) => store.write(release);

  Future<MiniAppRelease> _readFallback(
    String appId,
    String runtimeId,
    Object remoteError,
    StackTrace remoteStackTrace,
  ) async {
    final cached = await store.read(appId, runtimeId);
    if (cached != null) {
      return cached;
    }
    Error.throwWithStackTrace(remoteError, remoteStackTrace);
  }
}
