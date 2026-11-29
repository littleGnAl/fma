part of 'sdk.dart';

/// Selects releases, prepares packages, and manages App sessions.
///
/// Each session keeps its version until it ends. Navigation sessions belong to
/// a Host; cross-App component sessions belong to their consumer. Ending a
/// session releases its resource references. Loaded code stays in the Dart VM.
final class MiniAppManager {
  /// Creates a manager with the supplied adapters.
  ///
  /// Configure [packageManager] to verify [runtimeId] and the host's trust
  /// policy. Use [MiniAppManager.http] for HTTP downloads and a file cache.
  MiniAppManager({
    required this.runtimeId,
    required this.catalog,
    required this.packageManager,
    required this.ddmRuntime,
    this.idleTimeout = const Duration(minutes: 5),
  });

  /// Creates a manager using HTTP and a local file cache.
  ///
  /// [baseUri] is the release service's base URL. [runtimeId] must match the
  /// compatibility fingerprint used when building the host and packages.
  /// [verifier] checks manifest signatures against the host's trust policy.
  ///
  /// Stores packages and healthy-release records in [cacheDirectory]. A new
  /// session can fall back to a recorded healthy release when the service is
  /// unavailable or a candidate fails preparation. The cache is available only
  /// while its files are retained.
  factory MiniAppManager.http({
    required Uri baseUri,
    required String runtimeId,
    required Directory cacheDirectory,
    required ManifestVerifier verifier,
    Duration idleTimeout = const Duration(minutes: 5),
  }) => MiniAppManager(
    runtimeId: runtimeId,
    catalog: CachingMiniAppReleaseCatalog(
      remote: HttpMiniAppReleaseCatalog(baseUri),
      store: FileMiniAppReleaseStore(
        Directory('${cacheDirectory.path}/releases'),
      ),
    ),
    packageManager: MiniAppPackageManager(
      transport: HttpMiniAppArtifactTransport(),
      store: FileMiniAppPackageStore(
        Directory('${cacheDirectory.path}/packages'),
      ),
      verifier: MiniAppPackageVerifier(
        verifier: verifier,
        expectedRuntimeId: runtimeId,
      ),
    ),
    ddmRuntime: const _FlutterDdmRuntime(),
    idleTimeout: idleTimeout,
  );

  /// Host compatibility fingerprint that every selected release must match.
  final String runtimeId;

  /// Selects candidate releases and records those that start successfully.
  final MiniAppReleaseCatalog catalog;

  /// Downloads, verifies, and caches packages before code loading.
  final MiniAppPackageManager packageManager;

  /// Loads verified bytecode and returns the DDM entry point's result.
  final MiniAppDdmRuntime ddmRuntime;

  /// How long to keep a session after its last reference is released.
  ///
  /// Defaults to five minutes. Using the session again cancels idle cleanup.
  final Duration idleTimeout;
  final _sessions = <(Object, String), _Session>{};
  final _starting = <(Object, String), Preparation<_Session>>{};
  final _prefetching = <Future<void>>{};
  final _componentPins = <(Object, String), MiniAppRelease>{};
  final _quarantined = <String, MiniAppException>{};
  var _nextId = 0;
  var _closed = false;
  Future<void>? _closing;

  // A loaded library outlives managers. Cache only factories, never asset bytes.
  static final _loaderFactories =
      Expando<Map<String, Future<MiniAppFactory>>>();

  /// Resolves, verifies, and caches a package for [appId].
  ///
  /// [appId] must be non-empty. Concurrent calls share package preparation for
  /// the same release. This does not load code, create an App, or mark a release
  /// healthy. Failures complete with [MiniAppException], including `scopeClosed`
  /// after shutdown.
  Future<void> prefetch(String appId) async {
    _checkOpen();
    final preparation = _prefetch(appId);
    _prefetching.add(preparation);
    try {
      await preparation;
    } on Object catch (error) {
      throw _exception(error, MiniAppErrorCode.downloadFailed);
    } finally {
      _prefetching.remove(preparation);
    }
  }

  Future<void> _prefetch(String appId) async {
    final release = await _resolve(appId);
    await packageManager.prepare(release);
  }

  Future<MiniAppRelease> _resolve(String appId) async {
    if (appId.isEmpty) {
      throw const MiniAppException(
        code: MiniAppErrorCode.invalidArguments,
        message: 'appId must not be empty.',
      );
    }
    final release = await catalog.resolve(appId, runtimeId);
    if (release.appId != appId || release.runtimeId != runtimeId) {
      throw const MiniAppException(
        code: MiniAppErrorCode.incompatibleRuntime,
        message: 'Release does not match the requested App/runtime.',
      );
    }
    return release;
  }

  void _checkOpen() {
    if (_closed) {
      throw const MiniAppException(
        code: MiniAppErrorCode.scopeClosed,
        message: 'Mini-app manager is closed.',
      );
    }
  }

  Future<_Lease> _acquire(
    String appId,
    Object owner, {
    bool component = false,
    List<String> ancestors = const [],
    void Function(MiniAppPreparationStage)? onStage,
  }) async {
    _checkOpen();
    final key = (owner, appId);
    var session = _sessions[key];
    if (session == null) {
      final opening = _starting.putIfAbsent(
        key,
        () => Preparation((update) => _start(appId, key, ancestors, update)),
      );
      try {
        session = await opening.observe(onStage);
      } finally {
        if (identical(_starting[key], opening)) _starting.remove(key);
      }
    }
    if (_closed) {
      await session.end();
      _checkOpen();
    }
    if (component)
      _componentPins.putIfAbsent(key, () => session!.scope.release);
    return session.retain();
  }

  Future<_Session> _start(
    String appId,
    (Object, String) key,
    List<String> ancestors,
    void Function(MiniAppPreparationStage) onStage,
  ) async {
    final release = _componentPins[key] ?? await _resolve(appId);
    try {
      return await _startRelease(release, key, ancestors, onStage);
    } on Object {
      final catalog = this.catalog;
      if (!_componentPins.containsKey(key) &&
          catalog is CachingMiniAppReleaseCatalog) {
        final current = await catalog.current(appId, runtimeId);
        if (current != null &&
            current.appId == appId &&
            current.runtimeId == runtimeId &&
            current.cacheKey != release.cacheKey &&
            !_quarantined.containsKey(current.cacheKey)) {
          return _startRelease(current, key, ancestors, onStage);
        }
      }
      rethrow;
    }
  }

  Future<_Session> _startRelease(
    MiniAppRelease release,
    (Object, String) key,
    List<String> ancestors,
    void Function(MiniAppPreparationStage) onStage,
  ) async {
    final previousFailure = _quarantined[release.cacheKey];
    if (previousFailure != null) throw previousFailure;
    try {
      return await _createSession(release, key, ancestors, onStage);
    } on Object catch (error) {
      final failure = _exception(error, MiniAppErrorCode.downloadFailed);
      final cause = failure.cause;
      final beforeVm =
          cause is MiniAppDdmLoadException &&
          cause.state == MiniAppDdmLoadState.notEnteredVm;
      if (!beforeVm &&
          const {
            MiniAppErrorCode.integrityFailed,
            MiniAppErrorCode.incompatibleRuntime,
            MiniAppErrorCode.invalidEntrypoint,
            MiniAppErrorCode.appInitializationFailed,
            MiniAppErrorCode.bytecodeLoadFailed,
          }.contains(failure.code)) {
        _quarantined[release.cacheKey] = failure;
      }
      throw failure;
    }
  }

  Future<_Session> _createSession(
    MiniAppRelease release,
    (Object, String) key,
    List<String> ancestors,
    void Function(MiniAppPreparationStage) onStage,
  ) async {
    final package = await packageManager.prepare(release, onStage: onStage);
    final manifest = package.manifest;
    if (manifest.appId != release.appId ||
        manifest.version != release.version ||
        manifest.buildId != release.buildId ||
        manifest.runtimeId != runtimeId ||
        manifest.modules.length != 1 ||
        !manifest.modules.containsKey('main')) {
      throw const MiniAppException(
        code: MiniAppErrorCode.integrityFailed,
        message: 'Signed package does not match the release.',
      );
    }
    onStage(MiniAppPreparationStage.loading);
    final factories = _loaderFactories[ddmRuntime] ??= {};
    final loading = factories.putIfAbsent(release.cacheKey, () async {
      final entry = await ddmRuntime.load(package.moduleBytes('main'));
      if (entry is! MiniAppFactory) {
        throw const MiniAppException(
          code: MiniAppErrorCode.invalidEntrypoint,
          message: 'DDM entry point must return MiniAppFactory.',
        );
      }
      return entry;
    });
    final MiniAppFactory factory;
    try {
      factory = await loading;
    } on MiniAppDdmLoadException catch (error) {
      if (error.state == MiniAppDdmLoadState.notEnteredVm &&
          identical(factories[release.cacheKey], loading)) {
        factories.remove(release.cacheKey);
      }
      throw _exception(error, MiniAppErrorCode.bytecodeLoadFailed);
    } on Object catch (error) {
      throw _exception(error, MiniAppErrorCode.bytecodeLoadFailed);
    }
    onStage(MiniAppPreparationStage.creating);
    final scope = _Scope(release, '${release.appId}-${++_nextId}', package);
    MiniApp? app;
    try {
      app = factory(scope);
      await app.onLifecycle(
        const MiniAppLifecycleEvent.app(MiniAppLifecycleType.appLaunch),
      );
    } on Object catch (error) {
      try {
        await app?.close();
      } on Object catch (cleanupError, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: cleanupError, stack: stack),
        );
      } finally {
        scope._bytes = null;
      }
      throw MiniAppException(
        code: MiniAppErrorCode.appInitializationFailed,
        message: 'App initialization failed.',
        cause: error,
      );
    }
    late final _Session session;
    session = _Session(app, scope, this, [...ancestors, release.appId], () {
      if (identical(_sessions[key], session)) _sessions.remove(key);
      _componentPins.removeWhere(
        (key, _) => identical(key.$1, session.componentOwner),
      );
    });
    _sessions[key] = session;
    return session;
  }

  /// Stops accepting work and waits for preparation and session cleanup.
  ///
  /// Unmount all Hosts using this manager before awaiting this Future. Cleanup
  /// waits for active page and component references to be released. Repeated
  /// calls return the same Future. Closing retains disk caches and loaded code.
  /// The manager cannot be reopened.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    for (final preparation in [
      ..._prefetching,
      ..._starting.values.map((opening) => opening.future),
    ]) {
      try {
        await preparation;
      } on Object {
        /* Delivered to its request. */
      }
    }
    await Future.wait(
      _sessions.values.toList().map((session) => session.end()),
    );
  }
}

final class _FlutterDdmRuntime implements MiniAppDdmRuntime {
  const _FlutterDdmRuntime();
  @override
  Future<Object?> load(Uint8List bytecode) async {
    try {
      return await loadModuleFromBytes(bytecode);
    } on Object catch (error) {
      throw MiniAppDdmLoadException(
        state: MiniAppDdmLoadState.mayHaveEnteredVm,
        message: '$error',
      );
    }
  }
}

final class _Lease {
  _Lease(this.session);
  final _Session session;
  bool _released = false;
  void release() {
    if (_released) return;
    _released = true;
    session.release();
  }
}

final class _Session {
  _Session(this.app, this.scope, this.manager, this.lineage, this.onEnded);
  final MiniApp app;
  final _Scope scope;
  final MiniAppManager manager;
  final List<String> lineage;
  final componentOwner = Object();
  final VoidCallback onEnded;
  int references = 0;
  int visible = 0;
  Timer? _idle;
  bool _ending = false;
  bool _cleanupStarted = false;
  bool _healthy = false;
  Future<void> _events = Future<void>.value();
  final _ended = Completer<void>();

  _Lease retain() {
    if (_ending)
      throw const MiniAppException(
        code: MiniAppErrorCode.scopeClosed,
        message: 'App is ending.',
      );
    _idle?.cancel();
    references++;
    return _Lease(this);
  }

  void release() {
    references--;
    assert(references >= 0);
    if (references == 0) {
      if (_ending) {
        unawaited(_cleanup());
      } else {
        _idle = Timer(manager.idleTimeout, () => unawaited(end()));
      }
    }
  }

  Future<void> emit(MiniAppLifecycleEvent event) {
    final delivered = _events.then((_) => app.onLifecycle(event));
    _events = delivered.catchError((Object error, StackTrace stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'mini_app_sdk',
          context: ErrorDescription('dispatching ${event.type}'),
        ),
      );
    });
    return delivered;
  }

  void visibility(bool shown) {
    final before = visible;
    visible += shown ? 1 : -1;
    assert(visible >= 0);
    if ((before == 0) != (visible == 0)) {
      unawaited(
        emit(
          MiniAppLifecycleEvent.app(
            visible == 0
                ? MiniAppLifecycleType.appHide
                : MiniAppLifecycleType.appShow,
          ),
        ).catchError((Object _) {}),
      );
    }
  }

  Future<void> healthy() async {
    if (_healthy) return;
    _healthy = true;
    await manager.catalog.promote(scope.release);
  }

  Future<void> end() {
    _ending = true;
    _idle?.cancel();
    onEnded();
    if (references == 0) unawaited(_cleanup());
    return _ended.future;
  }

  Future<void> _cleanup() async {
    if (_cleanupStarted) return;
    _cleanupStarted = true;
    try {
      try {
        await emit(
          const MiniAppLifecycleEvent.app(MiniAppLifecycleType.appClose),
        );
      } finally {
        await app.close();
      }
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'mini_app_sdk',
          context: ErrorDescription('closing an App'),
        ),
      );
    } finally {
      scope._bytes = null;
      _ended.complete();
    }
  }
}
