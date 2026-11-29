part of 'sdk.dart';

/// Creates an App for the session [scope].
///
/// Return this function from the DDM entry point. The SDK can call it for
/// multiple sessions, so keep session state in each returned [MiniApp].
typedef MiniAppFactory = MiniApp Function(MiniAppScope scope);

/// Builds a page in its App's session.
///
/// Flutter may call this again when rebuilding. Keep page state in the Widget
/// and use its [BuildContext] with [MiniAppNavigator.of] for navigation.
typedef MiniPageFactory = Widget Function(MiniPageContext context);

/// Builds a shared component in its provider's session.
///
/// Each mount has its own Widget state. Components receive no page lifecycle
/// events.
typedef MiniPageSharedComponentFactory = Widget Function(
  MiniPageContext context,
);

/// The App object for one running mini-app session.
///
/// Defines pages and shared components through its factories. The SDK manages
/// the session and delivers lifecycle events.
abstract interface class MiniApp {
  /// Returns a page builder for [route] using [args].
  ///
  /// The SDK supplies an absolute App path such as `/detail`, without a query
  /// or fragment. Validate [args] here. Throw [MiniAppException] with
  /// [MiniAppErrorCode.routeNotFound] for an unknown route or
  /// [MiniAppErrorCode.invalidArguments] for invalid arguments.
  MiniPageFactory pageFactory(String route, {Object? args});

  /// Returns a shared-component builder for [route] using [args].
  ///
  /// Uses the same route rules as [pageFactory]. Validate [args] here; they can
  /// change while the component is mounted. Throw [MiniAppException] with
  /// [MiniAppErrorCode.componentNotFound] for an unknown [route], or
  /// [MiniAppErrorCode.invalidArguments] for invalid arguments.
  MiniPageSharedComponentFactory componentFactory(String route, {Object? args});

  /// Handles an App or page [event]. Events run in order for each App.
  ///
  /// The SDK waits for launch before using the App and for page load before
  /// showing the page. Errors in either callback can fail preparation.
  /// Visibility and cleanup errors are reported through [FlutterError].
  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event);

  /// Releases the App's resources when its session ends.
  ///
  /// Called after `appClose`, or during cleanup if `appLaunch` fails. The SDK
  /// invalidates the resource scope after cleanup, even if this method throws.
  FutureOr<void> close();
}

/// Identifies a session and provides access to its packaged resources.
///
/// A session keeps the same version until it ends. Shared components use their
/// provider's scope.
abstract interface class MiniAppScope {
  /// Stable application identifier, shared by all releases of this App.
  String get appId;

  /// Package version selected for this session.
  String get version;

  /// Session identifier, unique within its manager.
  String get sessionId;

  /// SHA-256 digest of this session's complete package.
  String get packageHash;

  /// Packaged resources, readable until session cleanup completes.
  MiniAppAssets get assets;
}

/// Read-only access to assets declared in the verified package.
abstract interface class MiniAppAssets {
  /// Returns a read-only byte view of the asset at [path].
  ///
  /// Use relative slash-separated names, without empty, `.` or `..` segments.
  /// Throws [MiniAppException] with [MiniAppErrorCode.invalidArguments] for an
  /// invalid path, [MiniAppErrorCode.assetNotFound] for an undeclared asset, or
  /// [MiniAppErrorCode.scopeClosed] after cleanup. Bytes already retained by
  /// the caller remain usable after the scope closes.
  Uint8List bytes(String path);
}

/// Context passed to a page or shared-component builder.
///
/// Provides the owning [scope]. For navigation, use the Widget's [BuildContext]
/// with [MiniAppNavigator.of].
abstract interface class MiniPageContext {
  /// The page's App scope, or the provider scope for a shared component.
  MiniAppScope get scope;
}

/// App and page notifications delivered through [MiniApp.onLifecycle].
enum MiniAppLifecycleType {
  /// The App was created and must finish initialization before use.
  appLaunch,

  /// The session gained its first visible page or component in the foreground.
  appShow,

  /// The session no longer has a visible foreground page or component.
  appHide,

  /// The session is being cleaned up, immediately before [MiniApp.close].
  appClose,

  /// A page factory resolved successfully; the page has not yet been committed.
  pageLoad,

  /// The page became the current route while the host was in the foreground.
  pageShow,

  /// The page reached its first visible post-frame callback, once per page.
  pageReady,

  /// A shown page was covered, removed, or moved into the background.
  pageHide,

  /// A loaded page is being released, including cancellation after page load.
  pageUnload,
}

/// An App or page lifecycle event.
final class MiniAppLifecycleEvent {
  /// Creates an App notification with no page fields.
  ///
  /// Asserts that [type] is an App lifecycle type.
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

  /// Creates a page notification for [pageId], [route], and its original [args].
  ///
  /// Asserts that [type] is a page lifecycle type.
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

  /// The lifecycle transition.
  final MiniAppLifecycleType type;

  /// Page-instance identifier within the Host, or null for App events.
  final String? pageId;

  /// Absolute App route, or null for App events.
  final String? route;

  /// Original navigation arguments; null for App events or absent arguments.
  final Object? args;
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
  if (error is MiniAppException &&
      !const {
        MiniAppErrorCode.downloadFailed,
        MiniAppErrorCode.installFailed,
        MiniAppErrorCode.bytecodeLoadFailed,
      }.contains(error.code))
    return false;
  final cause = error is MiniAppException ? error.cause : error;
  return cause is IOException ||
      cause is TimeoutException ||
      (cause is MiniAppDdmLoadException &&
          cause.state == MiniAppDdmLoadState.notEnteredVm);
}
