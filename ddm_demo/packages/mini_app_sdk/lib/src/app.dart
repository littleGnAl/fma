part of 'sdk.dart';

typedef MiniAppFactory = MiniApp Function(MiniAppScope scope);
typedef MiniPageFactory = Widget Function(MiniPageContext context);
typedef MiniPageSharedComponentFactory = Widget Function(
  MiniPageContext context,
);

abstract interface class MiniApp {
  MiniPageFactory pageFactory(String route, {Object? args});
  MiniPageSharedComponentFactory componentFactory(String route, {Object? args});
  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event);
  FutureOr<void> close();
}

abstract interface class MiniAppScope {
  String get appId;
  String get version;
  String get sessionId;
  String get packageHash;
  MiniAppAssets get assets;
}

abstract interface class MiniAppAssets {
  Uint8List bytes(String path);
}

abstract interface class MiniPageContext {
  MiniAppScope get scope;
}

enum MiniAppLifecycleType {
  appLaunch,
  appShow,
  appHide,
  appClose,
  pageLoad,
  pageShow,
  pageReady,
  pageHide,
  pageUnload,
}

final class MiniAppLifecycleEvent {
  const MiniAppLifecycleEvent.app(this.type)
    : assert(
        type == MiniAppLifecycleType.appLaunch ||
            type == MiniAppLifecycleType.appShow ||
            type == MiniAppLifecycleType.appHide ||
            type == MiniAppLifecycleType.appClose,
      ),
      pageId = null,
      route = null,
      args = null;

  const MiniAppLifecycleEvent.page({
    required this.type,
    required String pageId,
    required String route,
    this.args,
  }) : assert(
         type == MiniAppLifecycleType.pageLoad ||
             type == MiniAppLifecycleType.pageShow ||
             type == MiniAppLifecycleType.pageReady ||
             type == MiniAppLifecycleType.pageHide ||
             type == MiniAppLifecycleType.pageUnload,
       ),
       pageId = pageId,
       route = route;

  final MiniAppLifecycleType type;
  final String? pageId;
  final String? route;
  final Object? args;
}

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

final class _Scope implements MiniAppScope, MiniAppAssets {
  _Scope(this.release, this.sessionId, VerifiedMiniAppPackage package)
    : _bytes = {
        for (final name in package.manifest.assets.keys)
          name: package.assetBytes(name).asUnmodifiableView(),
      };
  final MiniAppRelease release;
  Map<String, Uint8List>? _bytes;
  @override
  final String sessionId;
  @override
  String get appId => release.appId;
  @override
  String get version => release.version;
  @override
  String get packageHash => release.packageSha256;
  @override
  MiniAppAssets get assets => this;

  @override
  Uint8List bytes(String path) {
    final resources = _bytes;
    if (resources == null) {
      throw const MiniAppException(
        code: MiniAppErrorCode.scopeClosed,
        message: 'App scope is closed.',
      );
    }
    if (path.startsWith('/') ||
        path.contains('\\') ||
        path
            .split('/')
            .any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw const MiniAppException(
        code: MiniAppErrorCode.invalidArguments,
        message: 'Invalid asset path.',
      );
    }
    return resources[path] ??
        (throw MiniAppException(
          code: MiniAppErrorCode.assetNotFound,
          message: 'Unknown asset: $path',
        ));
  }
}

final class _PageContext implements MiniPageContext {
  const _PageContext(this.scope);
  @override
  final MiniAppScope scope;
}

void _validateRoute(String route) {
  if (!route.startsWith('/') ||
      route.contains('?') ||
      route.contains('#') ||
      route.contains('\\') ||
      (route != '/' &&
          route
              .substring(1)
              .split('/')
              .any((s) => s.isEmpty || s == '.' || s == '..'))) {
    throw const MiniAppException(
      code: MiniAppErrorCode.invalidRoute,
      message: 'Expected an absolute App route.',
    );
  }
}

MiniAppException _exception(Object error, MiniAppErrorCode fallback) {
  if (error is MiniAppException) return error;
  if (error is MiniAppPackageException) {
    return MiniAppException(
      code: error.code == MiniAppPackageError.incompatibleRuntime
          ? MiniAppErrorCode.incompatibleRuntime
          : MiniAppErrorCode.integrityFailed,
      message: error.message,
      cause: error,
    );
  }
  return MiniAppException(
    code: fallback,
    message: 'Mini-app operation failed.',
    cause: error,
  );
}

bool _canRetryPreparation(Object error) {
  final cause = error is MiniAppException ? error.cause : error;
  return cause is IOException ||
      cause is TimeoutException ||
      (cause is MiniAppDdmLoadException &&
          cause.state == MiniAppDdmLoadState.notEnteredVm);
}
