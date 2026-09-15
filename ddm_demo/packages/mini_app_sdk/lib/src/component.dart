part of 'sdk.dart';

typedef MiniAppComponentErrorBuilder = Widget Function(
  BuildContext context,
  MiniAppException error,
  VoidCallback? retry,
);

class MiniAppComponent extends StatefulWidget {
  const MiniAppComponent({
    super.key,
    required this.appId,
    required this.route,
    this.args,
    this.loadingBuilder,
    this.errorBuilder,
  });

  final String appId;
  final String route;
  final Object? args;
  final WidgetBuilder? loadingBuilder;
  final MiniAppComponentErrorBuilder? errorBuilder;

  @override
  State<MiniAppComponent> createState() => _ComponentState();
}

class _ComponentState extends State<MiniAppComponent>
    with WidgetsBindingObserver {
  _Source? _consumer;
  _Lease? _lease;
  MiniPageSharedComponentFactory? _builder;
  MiniAppException? _error;
  bool _retryable = false;
  int _generation = 0;
  bool _shown = false;
  bool _foreground = true;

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
    final source = context
        .dependOnInheritedWidgetOfExactType<_Binding>()
        ?.source;
    if (!identical(source, _consumer)) {
      _release();
      _consumer = source;
      unawaited(_prepare());
    } else if (source == null) {
      _error = const MiniAppException(
        code: MiniAppErrorCode.navigatorUnavailable,
        message: 'MiniAppComponent requires MiniAppHost.',
      );
    }
    _scheduleVisibility();
  }

  @override
  void didUpdateWidget(MiniAppComponent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appId != widget.appId || oldWidget.route != widget.route) {
      _release();
      unawaited(_prepare());
    } else if (oldWidget.args != widget.args && _error != null) {
      unawaited(_prepare());
    } else if (oldWidget.args != widget.args && _lease != null) {
      try {
        _builder = _lease!.session.app.componentFactory(
          widget.route,
          args: widget.args,
        );
        _error = null;
      } on Object catch (error) {
        _release();
        _error = _exception(error, MiniAppErrorCode.invalidArguments);
      }
    }
  }

  Future<void> _prepare() async {
    final source = _consumer;
    if (source == null) return;
    final generation = ++_generation;
    _error = null;
    _retryable = false;
    _builder = null;
    try {
      _validateRoute(widget.route);
      if (widget.appId.isEmpty)
        throw const MiniAppException(
          code: MiniAppErrorCode.invalidArguments,
          message: 'appId must not be empty.',
        );
      final consumer = source.session;
      if (consumer != null &&
          consumer.scope.appId != widget.appId &&
          consumer.lineage.contains(widget.appId)) {
        throw const MiniAppException(
          code: MiniAppErrorCode.componentDependencyCycle,
          message: 'Cross-App component dependency cycle.',
        );
      }
      final lease = consumer?.scope.appId == widget.appId
          ? consumer!.retain()
          : await source.host.widget.manager._acquire(
              widget.appId,
              consumer?.componentOwner ?? source.host._componentOwner,
              component: true,
              ancestors: consumer?.lineage ?? const [],
            );
      if (!mounted || generation != _generation || !source.alive) {
        lease.release();
        return;
      }
      _lease = lease;
      final builder = lease.session.app.componentFactory(
        widget.route,
        args: widget.args,
      );
      setState(() {
        _builder = builder;
      });
      _scheduleVisibility();
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      _retryable = _lease == null && _canRetryPreparation(error);
      _release();
      setState(() {
        _error = _exception(error, MiniAppErrorCode.downloadFailed);
      });
    }
  }

  void _scheduleVisibility() {
    final route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _visibility(
        _foreground && (route?.isCurrent ?? true) && _builder != null,
      );
      if (_shown) {
        unawaited(
          _lease!.session.healthy().catchError((
            Object error,
            StackTrace stack,
          ) {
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
    _lease?.session.visibility(shown);
  }

  void _release() {
    _generation++;
    _visibility(false);
    _lease?.release();
    _lease = null;
    _builder = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _visibility(
      _foreground &&
          (ModalRoute.of(context)?.isCurrent ?? true) &&
          _builder != null,
    );
    if (_foreground) _scheduleVisibility();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      final generation = _generation;
      void retry() {
        if (!mounted || generation != _generation) return;
        setState(() {
          unawaited(_prepare());
        });
      }

      return widget.errorBuilder?.call(
            context,
            error,
            _retryable ? retry : null,
          ) ??
          Text('Unable to open component (${error.code.name})');
    }
    final lease = _lease;
    final builder = _builder;
    if (lease == null || builder == null) {
      return widget.loadingBuilder?.call(context) ?? const SizedBox.shrink();
    }
    return _SourceScope(
      key: ValueKey(lease.session.scope.sessionId),
      host: _consumer!.host,
      session: lease.session,
      child: Builder(
        builder: (_) => builder(_PageContext(lease.session.scope)),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }
}
