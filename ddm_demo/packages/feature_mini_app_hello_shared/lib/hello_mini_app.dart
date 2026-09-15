import 'dart:async';
import 'dart:convert';

import 'package:host_api/material_mini_app.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

MiniAppFactory createHelloMiniAppFactory(String versionLabel) =>
    (scope) => _HelloApp(scope, versionLabel);

final class _HelloApp implements MiniApp {
  _HelloApp(this.scope, this.versionLabel);

  final MiniAppScope scope;
  final String versionLabel;

  @override
  MiniPageFactory pageFactory(String route, {Object? args}) {
    final parameters = _parameters(args);
    return switch (route) {
      '/home' => (context) => _HelloHome(
        scope: context.scope,
        versionLabel: versionLabel,
        args: parameters,
      ),
      '/detail' => (context) => _HelloDetail(
        scope: context.scope,
        versionLabel: versionLabel,
        args: parameters,
      ),
      _ => throw MiniAppException(
        code: MiniAppErrorCode.routeNotFound,
        message: 'Unknown hello page: $route',
      ),
    };
  }

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) {
    if (route != '/badge') {
      throw MiniAppException(
        code: MiniAppErrorCode.componentNotFound,
        message: 'Unknown hello component: $route',
      );
    }
    final parameters = _parameters(args);
    return (context) => _HelloBadge(scope: context.scope, args: parameters);
  }

  @override
  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event) {}

  @override
  FutureOr<void> close() {}
}

Map<String, Object?> _parameters(Object? args) {
  if (args == null) return const {};
  if (args is Map<String, Object?>) return args;
  throw const MiniAppException(
    code: MiniAppErrorCode.invalidArguments,
    message: 'Hello expects named arguments.',
  );
}

final class _HelloHome extends StatefulWidget {
  const _HelloHome({
    required this.scope,
    required this.versionLabel,
    required this.args,
  });
  final MiniAppScope scope;
  final String versionLabel;
  final Map<String, Object?> args;
  @override
  State<_HelloHome> createState() => _HelloHomeState();
}

final class _HelloHomeState extends State<_HelloHome> {
  @override
  void initState() {
    super.initState();
    if (widget.args['smokeRoute'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runSmoke());
    }
  }

  Future<void> _runSmoke() async {
    if (!mounted) return;
    final navigator = MiniAppNavigator.of(context);
    try {
      final trips = widget.args['detailTrips'] as int? ?? 1;
      final publish = widget.args['publishWhileOpen'];
      for (var index = 0; index < trips; index++) {
        if (index == 1 && publish is Future<void> Function()) await publish();
        if (!mounted) return;
        final result = await navigator.push<String>(
          '/detail',
          args: {'source': 'mounted-home-smoke', 'smokePop': true},
        );
        if (result != widget.scope.version) {
          throw StateError('Detail result did not use the locked version.');
        }
      }
      if (mounted) {
        navigator.pop<Map<String, Object?>>({
          'version': widget.scope.version,
          'sessionId': widget.scope.sessionId,
          'asset': utf8.decode(widget.scope.assets.bytes('message.txt')),
          'trips': trips,
        });
      }
    } on Object catch (error) {
      if (mounted) navigator.pop<Map<String, Object?>>({'error': '$error'});
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Hello ${widget.versionLabel}')),
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Hello Mini App ${widget.versionLabel}'),
          const SizedBox(height: 12),
          Text(utf8.decode(widget.scope.assets.bytes('message.txt'))),
          Text('Session ${widget.scope.sessionId}'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => MiniAppNavigator.of(context).push<String>(
              '/detail',
              args: {'source': 'home-${widget.versionLabel}'},
            ),
            child: Text('Open ${widget.versionLabel} detail'),
          ),
          MiniAppComponent(appId: widget.scope.appId, route: '/badge'),
        ],
      ),
    ),
  );
}

final class _HelloDetail extends StatefulWidget {
  const _HelloDetail({
    required this.scope,
    required this.versionLabel,
    required this.args,
  });
  final MiniAppScope scope;
  final String versionLabel;
  final Map<String, Object?> args;
  @override
  State<_HelloDetail> createState() => _HelloDetailState();
}

final class _HelloDetailState extends State<_HelloDetail> {
  @override
  void initState() {
    super.initState();
    if (widget.args['smokePop'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted)
          MiniAppNavigator.of(context).pop<String>(widget.scope.version);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Hello detail ${widget.versionLabel}')),
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Hello detail from ${widget.versionLabel}'),
          Text('Source: ${widget.args['source'] ?? 'direct'}'),
          FilledButton(
            onPressed: () =>
                MiniAppNavigator.of(context).pop<String>(widget.scope.version),
            child: const Text('Back'),
          ),
        ],
      ),
    ),
  );
}

final class _HelloBadge extends StatefulWidget {
  const _HelloBadge({required this.scope, required this.args});
  final MiniAppScope scope;
  final Map<String, Object?> args;
  @override
  State<_HelloBadge> createState() => _HelloBadgeState();
}

final class _HelloBadgeState extends State<_HelloBadge> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final onMounted = widget.args['onMounted'];
      if (onMounted is void Function(String)) onMounted(widget.scope.version);
    });
  }

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () => setState(() {
      _count++;
    }),
    child: Text('Shared hello ${widget.scope.version}: $_count'),
  );
}
