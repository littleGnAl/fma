import 'dart:async';
import 'dart:io';

import 'contracts.dart';
import 'release.dart';

/// Persists healthy release metadata independently of downloaded package bytes.
abstract interface class MiniAppReleaseStore {
  /// Reads the last healthy release for [appId] and [runtimeId].
  ///
  /// Returns `null` when no record exists. A record does not guarantee that its
  /// package bytes are still present in the package store.
  Future<MiniAppRelease?> read(String appId, String runtimeId);

  /// Reads a recorded release by its [cacheKey].
  ///
  /// Returns `null` when no record exists for that key.
  Future<MiniAppRelease?> readVersion(String cacheKey);

  /// Stores [release] by its cache key and makes it the current healthy release.
  ///
  /// Updating the current record must preserve other version records.
  Future<void> write(MiniAppRelease release);
}

/// Resolves releases remotely and falls back to the last locally healthy release.
///
/// Resolved candidates are saved only by [promote].
final class CachingMiniAppReleaseCatalog implements MiniAppReleaseCatalog {
  /// Uses [remote] to resolve releases and [store] to save healthy releases.
  const CachingMiniAppReleaseCatalog({
    required this.remote,
    required this.store,
  });

  /// The catalog consulted on each resolution attempt.
  final MiniAppReleaseCatalog remote;

  /// Stores release metadata when a release is promoted.
  final MiniAppReleaseStore store;

  /// Reads the locally healthy release without contacting [remote].
  ///
  /// Returns `null` when [store] has no record for this App and runtime.
  Future<MiniAppRelease?> current(String appId, String runtimeId) =>
      store.read(appId, runtimeId);

  /// Resolves remotely, falling back to [store] on [IOException] or
  /// [TimeoutException].
  ///
  /// If no fallback exists, rethrows the original remote error. Other errors
  /// propagate, including invalid metadata, missing releases, and incompatible
  /// runtimes. Successful resolution leaves [store] unchanged.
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

  /// Records [release] in [store] without calling [remote]'s promotion method.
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
