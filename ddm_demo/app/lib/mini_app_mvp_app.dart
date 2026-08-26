import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dynamic_modules/dynamic_modules.dart';
import 'package:flutter/material.dart';
import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_runtime/mini_app_runtime.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

class MiniAppMvpApp extends StatefulWidget {
  const MiniAppMvpApp({
    required this.baseUrl,
    required this.runtimeId,
    required this.developmentSigningKey,
    required this.autorunSmoke,
    required this.smokeRunId,
    required this.helloV1Version,
    required this.helloV2Version,
    super.key,
  });

  final String baseUrl;
  final String runtimeId;
  final String developmentSigningKey;
  final bool autorunSmoke;
  final String smokeRunId;
  final String helloV1Version;
  final String helloV2Version;

  @override
  State<MiniAppMvpApp> createState() => _MiniAppMvpAppState();
}

class _MiniAppMvpAppState extends State<MiniAppMvpApp> {
  final _hostNavigatorKey = GlobalKey<NavigatorState>();
  late final Uri _baseUri;
  late final MiniAppManager _manager;
  late final _DevelopmentReleaseController _releaseController;
  String _smokeStatus = 'Smoke check not requested.';

  @override
  void initState() {
    super.initState();
    _baseUri = Uri.parse(widget.baseUrl);
    final cacheRoot = Directory(
      '${Directory.systemTemp.path}/flutter_ddm_mini_app_mvp/'
      '${widget.smokeRunId.isEmpty ? 'manual' : widget.smokeRunId}',
    );
    _releaseController = _DevelopmentReleaseController(_baseUri);
    _manager = MiniAppManager(
      runtimeId: widget.runtimeId,
      catalog: CachingMiniAppReleaseCatalog(
        remote: HttpMiniAppReleaseCatalog(_baseUri),
        store: FileMiniAppReleaseStore(Directory('${cacheRoot.path}/releases')),
      ),
      packageManager: MiniAppPackageManager(
        transport: HttpMiniAppArtifactTransport(),
        store: FileMiniAppPackageStore(Directory('${cacheRoot.path}/packages')),
        verifier: MiniAppPackageVerifier(
          verifier: DevHmacManifestSigner(
            utf8.encode(widget.developmentSigningKey),
          ),
          expectedRuntimeId: widget.runtimeId,
        ),
      ),
      ddmRuntime: const _FlutterDdmRuntime(),
    );
    if (widget.autorunSmoke) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runSmokeCheck());
    }
  }

  Future<void> _runSmokeCheck() async {
    setState(() {
      _smokeStatus = 'Running real DDM v1 → v2 → v1 smoke check…';
    });
    final mountedMiniApps = <_MountedMiniApp>[];
    try {
      try {
        await _releaseController.activate(widget.helloV1Version);
      } on IOException {
        await _runOfflineSmokeCheck();
        return;
      } on TimeoutException {
        await _runOfflineSmokeCheck();
        return;
      }
      final first = await _openMountedMiniApp(
        expectedVersion: widget.helloV1Version,
        source: 'online-v1',
      );
      mountedMiniApps.add(first);
      await _releaseController.activate(widget.helloV2Version);
      final second = await _openMountedMiniApp(
        expectedVersion: widget.helloV2Version,
        source: 'online-v2',
      );
      mountedMiniApps.add(second);
      if (first.session.version != widget.helloV1Version) {
        throw StateError('The first session changed after publishing v2.');
      }
      await second.close();
      await first.runDetailRoundTrip();
      await first.close();
      await _releaseController.activate(widget.helloV1Version);
      final rollback = await _openMountedMiniApp(
        expectedVersion: widget.helloV1Version,
        source: 'online-rollback',
      );
      mountedMiniApps.add(rollback);
      await rollback.close();
      final message =
          'MINI_APP_MVP_SMOKE_PASS run=${widget.smokeRunId} '
          'versions=${widget.helloV1Version},${widget.helloV2Version},'
          '${widget.helloV1Version} mounted_routes=4';
      debugPrint(message);
      if (mounted) {
        setState(() {
          _smokeStatus = message;
        });
      }
    } on Object catch (error, stackTrace) {
      final message =
          'MINI_APP_MVP_SMOKE_FAIL run=${widget.smokeRunId} error=$error';
      debugPrint('$message\n$stackTrace');
      if (mounted) {
        setState(() {
          _smokeStatus = message;
        });
      }
    } finally {
      for (final miniApp in mountedMiniApps.reversed) {
        await miniApp.close();
      }
    }
  }

  Future<void> _runOfflineSmokeCheck() async {
    final offline = await _openMountedMiniApp(
      expectedVersion: widget.helloV1Version,
      source: 'offline-v1',
    );
    await offline.close();
    final message =
        'MINI_APP_MVP_OFFLINE_SMOKE_PASS run=${widget.smokeRunId} '
        'version=${widget.helloV1Version} mounted_routes=1';
    debugPrint(message);
    if (mounted) {
      setState(() {
        _smokeStatus = message;
      });
    }
  }

  Future<_MountedMiniApp> _openMountedMiniApp({
    required String expectedVersion,
    required String source,
  }) async {
    final navigator = _hostNavigatorKey.currentState;
    if (navigator == null) {
      throw StateError('Host Navigator is not mounted.');
    }
    final opened = Completer<MiniAppSession>();
    final navigated = Completer<void>();
    final gateKey = GlobalKey<_MiniAppGatePageState>();
    final route = MaterialPageRoute<void>(
      builder: (context) => _MiniAppGatePage(
        key: gateKey,
        manager: _manager,
        releaseController: _releaseController,
        location: MiniAppLocation.parse(
          'miniapp://hello/home?source=$source&smokeRoute=true',
        ),
        helloV1Version: widget.helloV1Version,
        helloV2Version: widget.helloV2Version,
        onOpened: (session) {
          if (!opened.isCompleted) {
            opened.complete(session);
          }
        },
        onOpenFailed: (error, stackTrace) {
          if (!opened.isCompleted) {
            opened.completeError(error, stackTrace);
          }
        },
        onNavigationRoundTrip: () {
          if (!navigated.isCompleted) {
            navigated.complete();
          }
        },
      ),
    );
    final routeFuture = navigator.push<void>(route);
    final miniApp = _MountedMiniApp(
      gateKey: gateKey,
      navigator: navigator,
      route: route,
      routeFuture: routeFuture,
    );
    try {
      final session = await opened.future.timeout(const Duration(seconds: 15));
      await navigated.future.timeout(const Duration(seconds: 15));
      if (session.version != expectedVersion) {
        throw StateError(
          'Mounted $source resolved ${session.version}, expected '
          '$expectedVersion.',
        );
      }
      miniApp.session = session;
      return miniApp;
    } on Object {
      await miniApp.close();
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _hostNavigatorKey,
      title: 'Flutter DDM Mini App MVP',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: _HostHomePage(
        manager: _manager,
        releaseController: _releaseController,
        baseUri: _baseUri,
        smokeStatus: _smokeStatus,
        helloV1Version: widget.helloV1Version,
        helloV2Version: widget.helloV2Version,
      ),
    );
  }
}

final class _MountedMiniApp {
  _MountedMiniApp({
    required this.gateKey,
    required this.navigator,
    required this.route,
    required this.routeFuture,
  });

  final GlobalKey<_MiniAppGatePageState> gateKey;
  final NavigatorState navigator;
  final Route<void> route;
  final Future<void> routeFuture;
  late MiniAppSession session;
  var _closed = false;

  Future<void> runDetailRoundTrip() async {
    final gate = gateKey.currentState;
    if (gate == null) {
      throw StateError('Mounted mini-app Gate is unavailable.');
    }
    await gate.runSmokeDetailRoundTrip();
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    if (route.isActive) {
      navigator.popUntil((candidate) => identical(candidate, route));
      navigator.pop();
    }
    await routeFuture.timeout(const Duration(seconds: 5));
  }
}

class _HostHomePage extends StatefulWidget {
  const _HostHomePage({
    required this.manager,
    required this.releaseController,
    required this.baseUri,
    required this.smokeStatus,
    required this.helloV1Version,
    required this.helloV2Version,
  });

  final MiniAppManager manager;
  final _DevelopmentReleaseController releaseController;
  final Uri baseUri;
  final String smokeStatus;
  final String helloV1Version;
  final String helloV2Version;

  @override
  State<_HostHomePage> createState() => _HostHomePageState();
}

class _HostHomePageState extends State<_HostHomePage> {
  String _releaseStatus = 'Local server starts with hello v1 active.';

  Future<void> _activate(String version) async {
    try {
      await widget.releaseController.activate(version);
      if (mounted) {
        setState(() {
          _releaseStatus = 'New sessions will use hello $version.';
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _releaseStatus = 'Release switch failed: $error';
        });
      }
    }
  }

  void _openMiniApp() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => _MiniAppGatePage(
          manager: widget.manager,
          releaseController: widget.releaseController,
          location: MiniAppLocation.parse('miniapp://hello/home'),
          helloV1Version: widget.helloV1Version,
          helloV2Version: widget.helloV2Version,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Flutter DDM Mini App MVP')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text('Repository: ${widget.baseUri}'),
          const SizedBox(height: 8),
          Text(_releaseStatus),
          const SizedBox(height: 8),
          Text(widget.smokeStatus),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _openMiniApp,
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open miniapp://hello/home'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _activate(widget.helloV2Version),
            child: Text(
              'Publish hello ${widget.helloV2Version} for new sessions',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _activate(widget.helloV1Version),
            child: Text('Roll back new sessions to ${widget.helloV1Version}'),
          ),
          const SizedBox(height: 24),
          const Text(
            'Offline check: open once, terminate the local server, restart '
            'the app, and open again. The cached release and .fmp are used.',
          ),
        ],
      ),
    );
  }
}

class _MiniAppGatePage extends StatefulWidget {
  const _MiniAppGatePage({
    required this.manager,
    required this.releaseController,
    required this.location,
    required this.helloV1Version,
    required this.helloV2Version,
    this.onOpened,
    this.onOpenFailed,
    this.onNavigationRoundTrip,
    super.key,
  });

  final MiniAppManager manager;
  final _DevelopmentReleaseController releaseController;
  final MiniAppLocation location;
  final String helloV1Version;
  final String helloV2Version;
  final ValueChanged<MiniAppSession>? onOpened;
  final void Function(Object error, StackTrace stackTrace)? onOpenFailed;
  final VoidCallback? onNavigationRoundTrip;

  @override
  State<_MiniAppGatePage> createState() => _MiniAppGatePageState();
}

class _MiniAppGatePageState extends State<_MiniAppGatePage> {
  late final _FlutterMiniAppNavigator _navigator;
  MiniAppSession? _session;
  Object? _page;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _navigator = _FlutterMiniAppNavigator(
      () => context,
      onNavigationRoundTrip: widget.onNavigationRoundTrip,
    );
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _page = null;
    });
    try {
      final opened = await widget.manager.open(
        widget.location,
        navigator: _navigator,
      );
      if (opened.page is! Widget) {
        throw StateError('Mini-app page factory did not return a Widget.');
      }
      _navigator.bind(opened.session);
      if (mounted) {
        setState(() {
          _session = opened.session;
          _page = opened.page;
        });
        widget.onOpened?.call(opened.session);
      } else {
        opened.session.close();
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Mini-app open failed: $error\n$stackTrace');
      widget.onOpenFailed?.call(error, stackTrace);
      if (mounted) {
        setState(() {
          _error = error;
        });
      }
    }
  }

  Future<void> runSmokeDetailRoundTrip() {
    return _navigator.push(
      '/detail',
      query: const <String, String>{
        'source': 'version-locked-session-smoke',
        'smokePop': 'true',
      },
    );
  }

  Future<void> _activate(String version) async {
    try {
      await widget.releaseController.activate(version);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Published $version. This session remains ${_session?.version}.',
            ),
          ),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Release switch failed: $error')),
        );
      }
    }
  }

  @override
  void dispose() {
    _session?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final page = _page;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          session == null ? 'Loading hello…' : 'hello ${session.version}',
        ),
        actions: <Widget>[
          PopupMenuButton<String>(
            onSelected: _activate,
            itemBuilder: (context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: widget.helloV2Version,
                child: Text('Publish ${widget.helloV2Version}'),
              ),
              PopupMenuItem<String>(
                value: widget.helloV1Version,
                child: Text('Rollback ${widget.helloV1Version}'),
              ),
            ],
          ),
        ],
      ),
      body: switch ((_error, page)) {
        (final Object error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('Open failed: $error'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _load, child: const Text('Retry')),
              ],
            ),
          ),
        ),
        (_, final Widget widget) => widget,
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

final class _FlutterMiniAppNavigator implements MiniAppNavigator {
  _FlutterMiniAppNavigator(this._context, {this.onNavigationRoundTrip});

  final BuildContext Function() _context;
  final VoidCallback? onNavigationRoundTrip;
  MiniAppSession? _session;

  void bind(MiniAppSession session) {
    _session = session;
  }

  @override
  Future<void> push(
    String path, {
    Map<String, String> query = const <String, String>{},
  }) async {
    final session = _session;
    if (session == null) {
      throw StateError('Mini-app navigator is not bound to a session.');
    }
    final page = session.buildPage(path, query: query);
    if (page is! Widget) {
      throw StateError('Mini-app page factory did not return a Widget.');
    }
    await Navigator.of(_context()).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text('${session.appId} ${session.version}')),
          body: page,
        ),
      ),
    );
    onNavigationRoundTrip?.call();
  }

  @override
  void pop() {
    Navigator.of(_context()).pop();
  }
}

final class _DevelopmentReleaseController {
  const _DevelopmentReleaseController(this.baseUri);

  final Uri baseUri;

  Future<void> activate(String version) async {
    final uri = baseUri
        .resolve('_admin/hello/active')
        .replace(queryParameters: <String, String>{'version': version});
    final client = HttpClient();
    const timeout = Duration(seconds: 5);
    client.connectionTimeout = timeout;
    try {
      final request = await client.postUrl(uri).timeout(timeout);
      final response = await request.close().timeout(timeout);
      await response.drain<void>().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Release switch returned HTTP ${response.statusCode}.',
          uri: uri,
        );
      }
    } finally {
      client.close(force: true);
    }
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
