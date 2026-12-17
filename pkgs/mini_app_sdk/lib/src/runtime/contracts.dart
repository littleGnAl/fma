import 'dart:typed_data';

import 'release.dart';

/// Selects compatible releases and records releases that ran successfully.
///
/// Selecting a candidate leaves the last healthy release unchanged. The manager
/// calls [promote] after a page or component has been shown successfully.
abstract interface class MiniAppReleaseCatalog {
  /// Resolves the candidate for [appId] and the host's [runtimeId].
  ///
  /// The returned release must match both identifiers. Implementations may fall
  /// back to a local release when offline. Failures complete the future with an
  /// error.
  Future<MiniAppRelease> resolve(String appId, String runtimeId);

  /// Records [release] as healthy for subsequent resolution or fallback.
  ///
  /// Acknowledges successful use locally. Catalogs that do not store health
  /// records may leave this empty. Server publication state remains unchanged.
  Future<void> promote(MiniAppRelease release);
}

/// Loads dynamic code through the host's Dart dynamic-module runtime.
abstract interface class MiniAppDdmRuntime {
  /// Loads [bytecode], invokes its entry point, and returns the result.
  ///
  /// The manager expects that result to be an App factory. Implementations
  /// should report failures with [MiniAppDdmLoadException] so the manager can
  /// decide whether retrying is safe. Loaded code cannot be unloaded through
  /// this interface.
  Future<Object?> load(Uint8List bytecode);
}

/// Whether a failed load may already have modified the VM's loaded libraries.
enum MiniAppDdmLoadState {
  /// The runtime guarantees that this attempt did not enter the VM loader.
  notEnteredVm,

  /// Code may have entered the VM; retrying must not assume a clean loader.
  mayHaveEnteredVm,
}

/// A DDM loading failure with the state needed to decide whether to retry.
final class MiniAppDdmLoadException implements Exception {
  /// Describes a loading failure with its VM loader [state].
  const MiniAppDdmLoadException({required this.state, required this.message});

  /// Whether the failed attempt may already have loaded code into the VM.
  final MiniAppDdmLoadState state;

  /// A diagnostic explanation of the loading failure.
  final String message;

  @override
  String toString() => 'MiniAppDdmLoadException($state): $message';
}
