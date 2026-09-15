import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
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
  final _componentMounted = Completer<String>();
  late final Uri _baseUri;
  late final MiniAppManager _manager;
  late final _DevelopmentReleaseController _releaseController;
  late MiniAppNavigator _navigator;
  String _smokeStatus = 'Smoke check not requested.';

  @override
  void initState() {
    super.initState();
    _baseUri = Uri.parse(widget.baseUrl);
    _releaseController = _DevelopmentReleaseController(_baseUri);
    _manager = MiniAppManager.http(
      baseUri: _baseUri,
      runtimeId: widget.runtimeId,
      cacheDirectory: Directory(
        '${Directory.systemTemp.path}/flutter_ddm_mini_app_mvp/'
        '${widget.smokeRunId.isEmpty ? 'manual' : widget.smokeRunId}',
      ),
      verifier: DevHmacManifestSigner(
        utf8.encode(widget.developmentSigningKey),
      ),
      // The smoke deliberately ends idle runs to exercise fresh version selection.
      idleTimeout: widget.autorunSmoke
          ? Duration.zero
          : const Duration(minutes: 5),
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
      var offline = false;
      try {
        await _releaseController.activate(widget.helloV1Version);
      } on IOException {
        offline = true;
      } on TimeoutException {
        offline = true;
      }
      final componentVersion = await _componentMounted.future.timeout(
        const Duration(seconds: 15),
      );
      if (componentVersion != widget.helloV1Version) {
        throw StateError(
          'Shared component used unexpected version $componentVersion.',
        );
      }
      if (offline) {
        await _openSmokePage(widget.helloV1Version);
        _reportSmoke(
          'MINI_APP_MVP_OFFLINE_SMOKE_PASS run=${widget.smokeRunId} '
          'version=${widget.helloV1Version} mounted_routes=1',
        );
        return;
      }
      await _openSmokePage(
        widget.helloV1Version,
        detailTrips: 2,
        publishWhileOpen: () =>
            _releaseController.activate(widget.helloV2Version),
      );
      await _openSmokePage(widget.helloV2Version);
      await _releaseController.activate(widget.helloV1Version);
      await _openSmokePage(widget.helloV1Version);
      _reportSmoke(
        'MINI_APP_MVP_SMOKE_PASS run=${widget.smokeRunId} '
        'versions=${widget.helloV1Version},${widget.helloV2Version},'
        '${widget.helloV1Version} mounted_routes=4 shared_component=true',
      );
    } on Object catch (error, stackTrace) {
      debugPrint('$stackTrace');
      _reportSmoke(
        'MINI_APP_MVP_SMOKE_FAIL run=${widget.smokeRunId} error=$error',
      );
    }
  }

  Future<void> _openSmokePage(
    String version, {
    int detailTrips = 1,
    Future<void> Function()? publishWhileOpen,
  }) async {
    final result = await _navigator
        .push<Map<String, Object?>>(
          '/home',
          appId: 'hello',
          args: {
            'smokeRoute': true,
            'detailTrips': detailTrips,
            'publishWhileOpen': ?publishWhileOpen,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (result == null ||
        result['version'] != version ||
        result['trips'] != detailTrips ||
        result['asset'] is! String) {
      throw StateError(
        'Mounted route returned $result; expected version $version.',
      );
    }
    // Flutter completes push before the pop transition disposes the page.
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  void _reportSmoke(String message) {
    debugPrint(message);
    if (mounted) {
      setState(() {
        _smokeStatus = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _hostNavigatorKey,
    title: 'Flutter DDM Mini App MVP',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
    ),
    builder: (context, child) => MiniAppHost(
      manager: _manager,
      navigatorKey: _hostNavigatorKey,
      child: child!,
    ),
    home: Builder(
      builder: (context) {
        _navigator = MiniAppNavigator.of(context);
        return _HostHomePage(
          releaseController: _releaseController,
          baseUri: _baseUri,
          smokeStatus: _smokeStatus,
          helloV1Version: widget.helloV1Version,
          helloV2Version: widget.helloV2Version,
          onComponentMounted: (version) {
            if (!_componentMounted.isCompleted) {
              _componentMounted.complete(version);
            }
          },
        );
      },
    ),
  );

  @override
  void dispose() {
    unawaited(_manager.close());
    super.dispose();
  }
}

class _HostHomePage extends StatefulWidget {
  const _HostHomePage({
    required this.onComponentMounted,
    required this.releaseController,
    required this.baseUri,
    required this.smokeStatus,
    required this.helloV1Version,
    required this.helloV2Version,
  });

  final ValueChanged<String> onComponentMounted;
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

  Future<void> _openMiniApp() async {
    try {
      await MiniAppNavigator.of(context).push('/home', appId: 'hello');
    } on MiniAppException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Open failed: ${error.code.name}')),
        );
      }
    }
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
          MiniAppComponent(
            appId: 'hello',
            route: '/badge',
            args: {'onMounted': widget.onComponentMounted},
          ),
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
