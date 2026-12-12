part of 'sdk.dart';

/// Opens mini-app pages and returns their results through [MiniAppHost].
///
/// Each push creates a new page, even when it reuses an App session. Requests
/// open in order; earlier pages can remain open while the next request starts.
abstract interface class MiniAppNavigator {
  /// Returns the navigator for the nearest mini-app scope above [context].
  ///
  /// Shared components navigate within their provider by default. Host UI must
  /// pass an App ID to [push]. This navigator is tied to [context] and is only
  /// valid while the Widget is mounted.
  ///
  /// Throws [MiniAppException] with [MiniAppErrorCode.sourceDisposed] if the
  /// context is unmounted, or [MiniAppErrorCode.navigatorUnavailable] if no
  /// Host is installed above it.
  static MiniAppNavigator of(BuildContext context) {
    if (!context.mounted) {
      throw const MiniAppException(
        code: MiniAppErrorCode.sourceDisposed,
        message: 'Navigation source is disposed.',
      );
    }
    final binding = context.dependOnInheritedWidgetOfExactType<_Binding>();
    if (binding == null) {
      throw const MiniAppException(
        code: MiniAppErrorCode.navigatorUnavailable,
        message: 'No MiniAppHost is installed.',
      );
    }
    return _Navigator(binding.source, context);
  }

  /// Opens [route] and waits for the page to return a result of type [T].
  ///
  /// [route] must be an absolute path such as `/detail`, without a query,
  /// fragment, backslash, or empty, `.` or `..` segments.
  ///
  /// Omit [appId] to use the calling App's session. Pass a non-empty [appId] to
  /// open an App managed by the Host's Navigator. These sessions are separate
  /// from component-provider sessions. Host UI must supply [appId].
  ///
  /// The SDK passes [args] directly to the page factory and lifecycle events,
  /// without serialization. The App validates the arguments.
  ///
  /// Starting an App shows a splash while preparing its page. A running session
  /// opens the page directly. Retry uses the same Future, which remains pending
  /// while the splash waits for a retry action. Cancelling preparation or
  /// returning without a result completes with null; other preparation errors
  /// complete with [MiniAppException]. Disposing the calling context cancels
  /// pending preparation.
  Future<T?> push<T extends Object?>(
    String route, {
    String? appId,
    Object? args,
  });

  /// Pops the current mini-app page and completes its [push] with [result].
  ///
  /// [T] must match the page's result type. Apps and components can only pop
  /// a current page in their own session. Host UI can pop any current mini-app
  /// page. A cross-App provider cannot pop the page that embeds its component.
  ///
  /// Throws [MiniAppException] with [MiniAppErrorCode.navigationDenied] when
  /// there is no permitted, poppable page, or
  /// [MiniAppErrorCode.sourceDisposed] when the caller has been disposed.
  void pop<T extends Object?>([T? result]);
}

/// Builds the splash Widget from the preparation state in [splash].
///
/// The Host calls this again when preparation state changes.
typedef MiniAppSplashWidgetBuilder = Widget Function(
  BuildContext context,
  MiniAppSplashContext splash,
);

/// Preparation status and actions for a navigation splash.
abstract interface class MiniAppSplashContext {
  /// App being opened.
  String get appId;

  /// Absolute page path requested within the App.
  String get route;

  /// Current preparation stage, including waiting for a retry.
  MiniAppPreparationStage get stage;

  /// Download fraction, or null when progress is unknown.
  ///
  /// Currently always null because the transport returns complete packages.
  double? get downloadProgress;

  /// Preparation error awaiting a retry or cancellation, or null.
  MiniAppException? get error;

  /// Retries preparation after a recoverable failure, or null when unavailable.
  ///
  /// Continues the original navigation Future. The callback has no effect
  /// after its attempt ends or the request is cancelled.
  VoidCallback? get retry;

  /// Cancels preparation, removes the splash, and returns null to the caller.
  ///
  /// Has no effect after preparation completes or the request finishes. Shared
  /// downloads or code loading may continue, but this page will not open.
  VoidCallback get cancel;
}

/// Installs the manager and navigation scope above a host Navigator.
///
/// Use the same [navigatorKey] as the enclosing `MaterialApp` and wrap its
/// Navigator in `MaterialApp.builder`. Only one Host may use a given key.
/// Replace this Widget with a new key to change [manager] or [navigatorKey].
///
/// The caller owns [manager]. Unmount its Hosts before awaiting manager
/// shutdown. Disposing a Host cancels pending requests and leaves the manager
/// available to other Hosts.
class MiniAppHost extends StatefulWidget {
  /// Installs mini-app services for [child] using [manager] and [navigatorKey].
  const MiniAppHost({
    super.key,
    required this.manager,
    required this.navigatorKey,
    required this.child,
    this.splashWidgetBuilder,
  });

  /// Manager used for this Host's lifetime.
  final MiniAppManager manager;

  /// Key of the Navigator on which mini-app routes are pushed.
  final GlobalKey<NavigatorState> navigatorKey;

  /// Subtree containing that Navigator and host UI that uses the SDK.
  final Widget child;

  /// Custom preparation UI; null uses the SDK's default splash.
  final MiniAppSplashWidgetBuilder? splashWidgetBuilder;

  @override
  State<MiniAppHost> createState() => _HostState();
}

class _HostState extends State<MiniAppHost> {
  static final _installed = Expando<_HostState>();
  final _requests = <_OpenRequest<Object?>>{};
  final _routes = <_OpenRequest<Object?>>[];
  Future<void> _queue = Future<void>.value();
  bool _checkingSources = false;
  int _nextPageId = 0;
  final _componentOwner = Object();

  @override
  void initState() {
    super.initState();
    if (_installed[widget.navigatorKey] != null) {
      throw StateError(
        'A MiniAppHost is already installed for this navigatorKey.',
      );
    }
    _installed[widget.navigatorKey] = this;
  }

  NavigatorState get navigator {
    final state = widget.navigatorKey.currentState;
    if (!mounted || state == null || !state.mounted) {
      throw const MiniAppException(
        code: MiniAppErrorCode.navigatorUnavailable,
        message: 'Host Navigator is not mounted.',
      );
    }
    return state;
  }

  Future<T?> enqueue<T extends Object?>(
    _Source source,
    BuildContext context,
    String appId,
    String route,
    Object? args,
    bool explicitApp,
  ) {
    final request = _OpenRequest<T>(
      this,
      source,
      context,
      appId,
      route,
      args,
      explicitApp,
      'page-${++_nextPageId}',
    );
    source.pending.add(request);
    _requests.add(request);
    _checkSourcesAfterFrame();
    _queue = _queue.then((_) => _open(request));
    return request.result.future;
  }

  void _checkSourcesAfterFrame() {
    if (_checkingSources) return;
    _checkingSources = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkingSources = false;
      if (!mounted) return;
      for (final request in _requests.toList()) {
        if (!request.committed && !request.valid) request.cancel();
      }
      if (_requests.any((request) => !request.committed)) {
        // Observe the next tree disposal, without requesting idle frames.
        _checkSourcesAfterFrame();
      }
    });
  }

  Future<void> _open<T extends Object?>(_OpenRequest<T> request) async {
    while (request.valid && !request.committed) {
      try {
        final existing = !request.explicitApp && request.source.session != null
            ? request.source.session
            : widget.manager._sessions[(this, request.appId)];
        if (existing == null && request.flutterRoute == null) _push(request);
        // Observe late completion even if cancellation wins the race.
        await Future.any<void>([
          _preparePage(request, existing),
          request.aborted.future,
        ]);
      } on Object catch (error, stack) {
        if (!request.valid) {
          request.cancel();
          return;
        }
        final retryable = request.lease == null && _canRetryPreparation(error);
        if (retryable && request.flutterRoute != null) {
          await request.waitForRetry(
            _exception(error, MiniAppErrorCode.downloadFailed),
          );
        } else {
          request.fail(error, stack);
        }
      }
    }
    if (!request.valid && !request.committed) request.cancel();
  }

  Future<void> _preparePage<T extends Object?>(
    _OpenRequest<T> request,
    _Session? existing,
  ) async {
    final lease = existing != null
        ? existing.retain()
        : await widget.manager._acquire(
            request.appId,
            this,
            onStage: request.updateStage,
          );
    if (!request.valid) {
      lease.release();
      request.cancel();
      return;
    }
    request.lease = lease;
    request.preparing = true;
    try {
      request.updateStage(MiniAppPreparationStage.resolvingPage);
      final builder = lease.session.app.pageFactory(
        request.route,
        args: request.args,
      );
      await lease.session.emit(request.event(MiniAppLifecycleType.pageLoad));
      request.loaded = true;
      if (!request.valid) {
        request.cancel();
        return;
      }
      request.builder = builder;
      if (request.flutterRoute == null) _push(request);
      request.committed = true;
      request.source.pending.remove(request);
      request.refresh();
    } finally {
      request.preparing = false;
      if (!request.valid || !request.committed) request.releasePage();
    }
  }

  void _push<T extends Object?>(_OpenRequest<T> request) {
    final route = MaterialPageRoute<T>(
      settings: RouteSettings(
        name: 'miniapp://${request.appId}${request.route}',
        arguments: request.args,
      ),
      builder: (context) => AnimatedBuilder(
        animation: request,
        builder: (context, _) {
          if (request.committed) return _Page(request: request);
          return widget.splashWidgetBuilder?.call(context, request) ??
              Scaffold(
                appBar: AppBar(title: Text('Opening ${request.appId}')),
                body: Center(
                  child: request.error == null
                      ? const CircularProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Unable to prepare this mini-app.'),
                            TextButton(
                              onPressed: request.retry,
                              child: const Text('Retry'),
                            ),
                            TextButton(
                              onPressed: request.cancel,
                              child: const Text('Cancel'),
                            ),
                          ],
                        ),
                ),
              );
        },
      ),
    );
    request.flutterRoute = route;
    _routes.add(request);
    navigator
        .push<T>(route)
        .then(
          request.finish,
          onError: (Object error, StackTrace stack) =>
              request.fail(error, stack),
        );
    unawaited(
      route.completed.then((_) {
        _routes.remove(request);
        request.releasePage();
        request.dispose();
      }),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _SourceScope(host: this, child: widget.child);

  @override
  void didUpdateWidget(MiniAppHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.manager != widget.manager ||
        oldWidget.navigatorKey != widget.navigatorKey) {
      throw StateError(
        'Replace MiniAppHost with a new key when changing its runtime.',
      );
    }
  }

  @override
  void dispose() {
    _installed[widget.navigatorKey] = null;
    for (final request in _requests.toList()) {
      if (request.committed) {
        request.finish(null);
      } else {
        request.cancel();
      }
    }
    widget.manager._componentPins.removeWhere(
      (key, _) => identical(key.$1, _componentOwner),
    );
    super.dispose();
  }
}

final class _Navigator implements MiniAppNavigator {
  const _Navigator(this.source, this.context);
  final _Source source;
  final BuildContext context;

  void _check() {
    if (!source.alive || !context.mounted) {
      throw const MiniAppException(
        code: MiniAppErrorCode.sourceDisposed,
        message: 'Navigation source is disposed.',
      );
    }
  }

  @override
  Future<T?> push<T extends Object?>(
    String route, {
    String? appId,
    Object? args,
  }) async {
    _check();
    _validateRoute(route);
    final target = appId ?? source.session?.scope.appId;
    if (target == null || target.isEmpty) {
      throw const MiniAppException(
        code: MiniAppErrorCode.invalidArguments,
        message: 'The host must specify a non-empty appId.',
      );
    }
    return source.host.enqueue<T>(
      source,
      context,
      target,
      route,
      args,
      appId != null,
    );
  }

  @override
  void pop<T extends Object?>([T? result]) {
    _check();
    final host = source.host;
    final current = host._routes
        .where((r) => r.flutterRoute?.isCurrent ?? false)
        .lastOrNull;
    if (current == null ||
        !host.navigator.canPop() ||
        (source.session != null &&
            !identical(source.session, current.lease?.session))) {
      throw const MiniAppException(
        code: MiniAppErrorCode.navigationDenied,
        message: 'This source cannot return the current page.',
      );
    }
    host.navigator.pop<T>(result);
  }
}

final class _Source {
  _Source(this.host, this.session);
  final _HostState host;
  final _Session? session;
  final pending = <_OpenRequest<Object?>>{};
  bool alive = true;
  void dispose() {
    alive = false;
    for (final request in pending.toList()) {
      request.cancel();
    }
  }
}

class _SourceScope extends StatefulWidget {
  const _SourceScope({
    super.key,
    required this.host,
    this.session,
    required this.child,
  });
  final _HostState host;
  final _Session? session;
  final Widget child;
  @override
  State<_SourceScope> createState() => _SourceScopeState();
}

class _SourceScopeState extends State<_SourceScope> {
  late final _source = _Source(widget.host, widget.session);
  @override
  Widget build(BuildContext context) =>
      _Binding(source: _source, child: widget.child);
  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }
}

class _Binding extends InheritedWidget {
  const _Binding({required this.source, required super.child});
  final _Source source;
  @override
  bool updateShouldNotify(_Binding oldWidget) => oldWidget.source != source;
}

final class _OpenRequest<T extends Object?> extends ChangeNotifier
    implements MiniAppSplashContext {
  _OpenRequest(
    this.host,
    this.source,
    this.context,
    this.appId,
    this.route,
    this.args,
    this.explicitApp,
    this.pageId,
  );
  final _HostState host;
  final _Source source;
  final BuildContext context;
  @override
  final String appId;
  @override
  final String route;
  final Object? args;
  final bool explicitApp;
  final String pageId;
  final result = Completer<T?>();
  final aborted = Completer<void>();
  _Lease? lease;
  MaterialPageRoute<T>? flutterRoute;
  MiniPageFactory? builder;
  bool committed = false;
  bool loaded = false;
  bool _unloaded = false;
  bool preparing = false;
  Completer<void>? _retry;
  @override
  MiniAppPreparationStage stage = MiniAppPreparationStage.resolving;
  @override
  double? get downloadProgress => null;
  @override
  MiniAppException? error;
  @override
  VoidCallback? get retry {
    final attempt = _retry;
    if (attempt == null) return null;
    return () {
      if (valid && identical(_retry, attempt) && !attempt.isCompleted) {
        attempt.complete();
      }
    };
  }

  bool get valid =>
      !result.isCompleted && source.alive && context.mounted && host.mounted;

  void refresh() => notifyListeners();

  void updateStage(MiniAppPreparationStage value) {
    if (!valid || committed) return;
    stage = value;
    refresh();
  }

  Future<void> waitForRetry(MiniAppException failure) async {
    error = failure;
    stage = MiniAppPreparationStage.awaitingRetry;
    final attempt = _retry = Completer<void>();
    refresh();
    await Future.any<void>([attempt.future, aborted.future]);
    _retry = null;
    if (!valid) return;
    error = null;
    stage = MiniAppPreparationStage.resolving;
    refresh();
  }

  MiniAppLifecycleEvent event(MiniAppLifecycleType type) =>
      MiniAppLifecycleEvent.page(
        type: type,
        pageId: pageId,
        route: route,
        args: args,
      );

  @override
  VoidCallback get cancel => () {
    if (committed || result.isCompleted) return;
    finish(null);
    _removePlaceholder();
  };

  void finish(T? value) {
    if (result.isCompleted) return;
    if (!committed && !aborted.isCompleted) aborted.complete();
    source.pending.remove(this);
    host._requests.remove(this);
    result.complete(value);
  }

  void fail(Object error, StackTrace stack) {
    if (result.isCompleted) {
      releasePage();
      return;
    }
    source.pending.remove(this);
    host._requests.remove(this);
    result.completeError(
      _exception(error, MiniAppErrorCode.downloadFailed),
      stack,
    );
    if (!aborted.isCompleted) aborted.complete();
    _removePlaceholder();
  }

  void _removePlaceholder() {
    final route = flutterRoute;
    if (route == null) {
      releasePage();
      return;
    }
    scheduleMicrotask(() {
      if (!host.mounted) return;
      final navigator = host.widget.navigatorKey.currentState;
      if (route.isActive && navigator != null && navigator.mounted) {
        navigator.removeRoute(route);
      }
    });
  }

  void releasePage() {
    if (_unloaded || preparing) return;
    final held = lease;
    if (held == null) return;
    _unloaded = true;
    if (loaded) {
      unawaited(
        held.session
            .emit(event(MiniAppLifecycleType.pageUnload))
            .catchError((Object _) {})
            .whenComplete(held.release),
      );
    } else {
      held.release();
    }
  }
}

class _Page extends StatefulWidget {
  const _Page({required this.request});
  final _OpenRequest<Object?> request;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with WidgetsBindingObserver {
  bool _shown = false;
  bool _ready = false;
  bool _foreground = true;
  _Session get session => widget.request.lease!.session;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleVisibility();
  }

  void _scheduleVisibility() {
    final route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _visibility((route?.isCurrent ?? false) && _foreground);
      if (_shown && !_ready) {
        _ready = true;
        unawaited(
          session
              .emit(widget.request.event(MiniAppLifecycleType.pageReady))
              .then((_) => session.healthy())
              .catchError((Object error, StackTrace stack) {
                FlutterError.reportError(
                  FlutterErrorDetails(exception: error, stack: stack),
                );
              }),
        );
      }
    });
  }

  void _visibility(bool shown) {
    if (shown == _shown) return;
    _shown = shown;
    session.visibility(shown);
    unawaited(
      session
          .emit(
            widget.request.event(
              shown
                  ? MiniAppLifecycleType.pageShow
                  : MiniAppLifecycleType.pageHide,
            ),
          )
          .catchError((Object _) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _visibility(_foreground && (ModalRoute.of(context)?.isCurrent ?? false));
    if (_foreground) _scheduleVisibility();
  }

  @override
  Widget build(BuildContext context) => _SourceScope(
    host: widget.request.host,
    session: session,
    child: Builder(
      builder: (_) => widget.request.builder!(_PageContext(session.scope)),
    ),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _visibility(false);
    widget.request.releasePage();
    super.dispose();
  }
}
