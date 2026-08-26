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
    super.key,
  });

  final String baseUrl;
  final String runtimeId;
  final String developmentSigningKey;
  final bool autorunSmoke;
  final String smokeRunId;

  @override
  State<MiniAppMvpApp> createState() => _MiniAppMvpAppState();
}

class _MiniAppMvpAppState extends State<MiniAppMvpApp> {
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
          signer: DevHmacManifestSigner(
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
    try {
      const navigator = _NoopMiniAppNavigator();
      try {
        await _releaseController.activate('1.0.0');
      } on IOException {
        await _runOfflineSmokeCheck(navigator);
        return;
      }
      final first = await _manager.open(
        MiniAppLocation.parse('miniapp://hello/home?source=smoke'),
        navigator: navigator,
      );
      await _releaseController.activate('2.0.0');
      final second = await _manager.open(
        MiniAppLocation.parse('miniapp://hello/home'),
        navigator: navigator,
      );
      final oldSessionDetail = first.session.buildPage('/detail');
      await _releaseController.activate('1.0.0');
      final rollback = await _manager.open(
        MiniAppLocation.parse('miniapp://hello/home'),
        navigator: navigator,
      );
      final pages = <Object>[
        first.page,
        second.page,
        oldSessionDetail,
        rollback.page,
      ];
      if (first.session.version != '1.0.0' ||
          second.session.version != '2.0.0' ||
          rollback.session.version != '1.0.0' ||
          pages.any((page) => page is! Widget)) {
        throw StateError('Smoke check returned unexpected sessions or pages.');
      }
      first.session.close();
      second.session.close();
      rollback.session.close();
      final message =
          'MINI_APP_MVP_SMOKE_PASS run=${widget.smokeRunId} '
          'versions=1.0.0,2.0.0,1.0.0';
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
    }
  }

  Future<void> _runOfflineSmokeCheck(MiniAppNavigator navigator) async {
    final offline = await _manager.open(
      MiniAppLocation.parse('miniapp://hello/home?source=offline-smoke'),
      navigator: navigator,
    );
    if (offline.session.version != '1.0.0' || offline.page is! Widget) {
      throw StateError('Offline smoke check did not restore hello v1.');
    }
    offline.session.close();
    final message =
        'MINI_APP_MVP_OFFLINE_SMOKE_PASS run=${widget.smokeRunId} '
        'version=1.0.0';
    debugPrint(message);
    if (mounted) {
      setState(() {
        _smokeStatus = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter DDM Mini App MVP',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: _HostHomePage(
        manager: _manager,
        releaseController: _releaseController,
        baseUri: _baseUri,
        smokeStatus: _smokeStatus,
      ),
    );
  }
}

class _HostHomePage extends StatefulWidget {
  const _HostHomePage({
    required this.manager,
    required this.releaseController,
    required this.baseUri,
    required this.smokeStatus,
  });

  final MiniAppManager manager;
  final _DevelopmentReleaseController releaseController;
  final Uri baseUri;
  final String smokeStatus;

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
            onPressed: () => _activate('2.0.0'),
            child: const Text('Publish hello v2 for new sessions'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _activate('1.0.0'),
            child: const Text('Roll back new sessions to v1'),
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
  });

  final MiniAppManager manager;
  final _DevelopmentReleaseController releaseController;
  final MiniAppLocation location;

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
    _navigator = _FlutterMiniAppNavigator(() => context);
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
      } else {
        opened.session.close();
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Mini-app open failed: $error\n$stackTrace');
      if (mounted) {
        setState(() {
          _error = error;
        });
      }
    }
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
            itemBuilder: (context) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: '2.0.0', child: Text('Publish v2')),
              PopupMenuItem<String>(value: '1.0.0', child: Text('Rollback v1')),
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
  _FlutterMiniAppNavigator(this._context);

  final BuildContext Function() _context;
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
  Future<Object?> load(Uint8List bytecode) => loadModuleFromBytes(bytecode);
}

final class _NoopMiniAppNavigator implements MiniAppNavigator {
  const _NoopMiniAppNavigator();

  @override
  void pop() {}

  @override
  Future<void> push(
    String path, {
    Map<String, String> query = const <String, String>{},
  }) async {}
}
