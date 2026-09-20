enum MiniAppErrorCode {
  invalidArguments,
  invalidRoute,
  navigatorUnavailable,
  sourceDisposed,
  navigationDenied,
  releaseNotFound,
  incompatibleRuntime,
  downloadFailed,
  integrityFailed,
  installFailed,
  bytecodeLoadFailed,
  invalidEntrypoint,
  appInitializationFailed,
  routeNotFound,
  componentNotFound,
  componentDependencyCycle,
  assetNotFound,
  scopeClosed,
  capabilityDenied,
}

final class MiniAppException implements Exception {
  const MiniAppException({
    required this.code,
    required this.message,
    this.cause,
  });
  final MiniAppErrorCode code;
  final String message;
  final Object? cause;
  @override
  String toString() => 'MiniAppException($code): $message';
}
