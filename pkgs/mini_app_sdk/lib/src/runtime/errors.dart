/// Categories of failures reported by the MiniApp SDK.
///
/// Use [MiniAppException.code] to handle errors and [MiniAppException.message]
/// for diagnostics.
enum MiniAppErrorCode {
  /// An argument is invalid for the requested operation.
  invalidArguments,

  /// A page or component route is not a valid absolute App path.
  invalidRoute,

  /// No usable host Navigator is installed for the caller.
  navigatorUnavailable,

  /// The context or source session for an operation has been disposed.
  sourceDisposed,

  /// The caller is not allowed to perform this navigation operation.
  navigationDenied,

  /// No published release was found for the requested App.
  releaseNotFound,

  /// The release or package does not match the host runtime contract.
  incompatibleRuntime,

  /// Release resolution or package preparation failed before opening.
  downloadFailed,

  /// Package contents or metadata failed integrity verification.
  integrityFailed,

  /// A verified package could not be installed in the package store.
  installFailed,

  /// The DDM runtime could not load the package's bytecode.
  bytecodeLoadFailed,

  /// The DDM entry point did not return the expected App factory.
  invalidEntrypoint,

  /// App creation or its launch lifecycle callback failed.
  appInitializationFailed,

  /// The App does not provide the requested page route.
  routeNotFound,

  /// The App does not provide the requested shared-component route.
  componentNotFound,

  /// Acquiring a component would create an App dependency cycle.
  componentDependencyCycle,

  /// The requested logical asset path is absent from the App package.
  assetNotFound,

  /// An operation requires a scope or manager that has already closed.
  scopeClosed,

  /// A requested capability is denied by the host or App.
  capabilityDenied,
}

/// An SDK failure with a stable category and optional underlying cause.
final class MiniAppException implements Exception {
  /// Describes a failure using [code], diagnostic [message], and optional [cause].
  const MiniAppException({
    required this.code,
    required this.message,
    this.cause,
  });

  /// The category used to handle this failure.
  final MiniAppErrorCode code;

  /// A diagnostic explanation of the failure.
  final String message;

  /// The original error, when this exception wraps a lower-level failure.
  final Object? cause;

  @override
  String toString() => 'MiniAppException($code): $message';
}
