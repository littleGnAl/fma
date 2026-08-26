import 'dart:collection';
import 'dart:typed_data';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'location.dart';
import 'package_manager.dart';
import 'release.dart';

abstract interface class MiniAppReleaseCatalog {
  Future<MiniAppRelease> resolve(String appId, String runtimeId);

  Future<void> promote(MiniAppRelease release);
}

abstract interface class MiniAppDdmRuntime {
  Future<Object?> load(Uint8List bytecode);
}

enum MiniAppDdmLoadState { notEnteredVm, mayHaveEnteredVm }

final class MiniAppDdmLoadException implements Exception {
  const MiniAppDdmLoadException({required this.state, required this.message});

  final MiniAppDdmLoadState state;
  final String message;

  @override
  String toString() => 'MiniAppDdmLoadException($state): $message';
}

final class MiniAppManager {
  MiniAppManager({
    required this.runtimeId,
    required this.catalog,
    required this.packageManager,
    required this.ddmRuntime,
  });

  final String runtimeId;
  final MiniAppReleaseCatalog catalog;
  final MiniAppPackageManager packageManager;
  final MiniAppDdmRuntime ddmRuntime;
  final Map<String, Future<_LoadedMiniAppDefinition>> _loadedDefinitions =
      <String, Future<_LoadedMiniAppDefinition>>{};
  var _nextSessionId = 1;

  Future<MiniAppOpenResult> open(
    MiniAppLocation location, {
    required MiniAppNavigator navigator,
  }) async {
    final release = await catalog.resolve(location.appId, runtimeId);
    _validateRelease(location, release);
    var definitionFuture = _loadedDefinitions[release.cacheKey];
    if (definitionFuture == null) {
      final package = await packageManager.prepare(release);
      _validatePackageMatchesRelease(package.manifest, release);
      definitionFuture = _loadedDefinitions.putIfAbsent(
        release.cacheKey,
        () => _loadDefinition(package),
      );
    }
    final _LoadedMiniAppDefinition definition;
    try {
      definition = await definitionFuture;
    } on MiniAppDdmLoadException catch (error) {
      if (error.state == MiniAppDdmLoadState.notEnteredVm &&
          identical(_loadedDefinitions[release.cacheKey], definitionFuture)) {
        _loadedDefinitions.remove(release.cacheKey);
      }
      rethrow;
    }
    await catalog.promote(release);
    final session = MiniAppSession._(
      definition: definition,
      navigator: navigator,
      sessionId: '${location.appId}-${_nextSessionId++}',
    );
    try {
      return MiniAppOpenResult(
        session: session,
        page: session.buildPage(location.path, query: location.query),
      );
    } on Object {
      session.close();
      rethrow;
    }
  }

  Future<_LoadedMiniAppDefinition> _loadDefinition(
    VerifiedMiniAppPackage package,
  ) async {
    if (package.manifest.modules.length != 1 ||
        !package.manifest.modules.containsKey('main')) {
      throw StateError('The MVP requires exactly one main module.');
    }
    final initializer = await ddmRuntime.load(package.moduleBytes('main'));
    if (initializer is! MiniAppInitializer) {
      throw StateError(
        'DDM entry point returned ${initializer.runtimeType}; '
        'expected MiniAppInitializer.',
      );
    }

    final transaction = _RegistrationTransaction(package.manifest);
    initializer(transaction);
    return transaction.commit(package);
  }

  void _validateRelease(MiniAppLocation location, MiniAppRelease release) {
    if (release.appId != location.appId || release.runtimeId != runtimeId) {
      throw StateError('Catalog returned a release for a different target.');
    }
  }

  void _validatePackageMatchesRelease(
    MiniAppManifest manifest,
    MiniAppRelease release,
  ) {
    if (manifest.appId != release.appId ||
        manifest.version != release.version ||
        manifest.buildId != release.buildId ||
        manifest.runtimeId != release.runtimeId) {
      throw StateError('Signed manifest does not match release metadata.');
    }
  }
}

final class MiniAppOpenResult {
  const MiniAppOpenResult({required this.session, required this.page});

  final MiniAppSession session;
  final Object page;
}

final class MiniAppSession {
  MiniAppSession._({
    required _LoadedMiniAppDefinition definition,
    required MiniAppNavigator navigator,
    required this.sessionId,
  }) : _definition = definition,
       _navigator = navigator;

  final _LoadedMiniAppDefinition _definition;
  final MiniAppNavigator _navigator;
  final String sessionId;
  var _closed = false;

  String get appId => _definition.manifest.appId;

  String get version => _definition.manifest.version;

  Object buildPage(
    String path, {
    Map<String, String> query = const <String, String>{},
  }) {
    if (_closed) {
      throw StateError('Mini-app session is closed.');
    }
    final factory = _definition.pageFactories[path];
    if (factory == null) {
      throw ArgumentError.value(path, 'path', 'Route is not registered.');
    }
    return factory(
      _MiniPageContext(
        appId: appId,
        version: version,
        sessionId: sessionId,
        path: path,
        query: query,
        navigator: _navigator,
        assets: _definition.assets,
      ),
    );
  }

  void close() {
    _closed = true;
  }
}

final class _RegistrationTransaction implements MiniAppRegistrar {
  _RegistrationTransaction(this.manifest);

  final MiniAppManifest manifest;
  final Map<String, MiniPageFactory> _pageFactories =
      <String, MiniPageFactory>{};

  @override
  void registerPage(String path, MiniPageFactory factory) {
    if (!manifest.routes.containsKey(path)) {
      throw StateError('Module registered undeclared route: $path');
    }
    if (_pageFactories.containsKey(path)) {
      throw StateError('Module registered duplicate route: $path');
    }
    _pageFactories[path] = factory;
  }

  _LoadedMiniAppDefinition commit(VerifiedMiniAppPackage package) {
    final declaredRoutes = manifest.routes.keys.toSet();
    final registeredRoutes = _pageFactories.keys.toSet();
    if (declaredRoutes.length != registeredRoutes.length ||
        !declaredRoutes.containsAll(registeredRoutes)) {
      throw StateError('Registered routes do not match the signed manifest.');
    }
    return _LoadedMiniAppDefinition(
      manifest: manifest,
      pageFactories: _pageFactories,
      assets: _VerifiedPackageAssets(package),
    );
  }
}

final class _LoadedMiniAppDefinition {
  _LoadedMiniAppDefinition({
    required this.manifest,
    required Map<String, MiniPageFactory> pageFactories,
    required this.assets,
  }) : pageFactories = Map<String, MiniPageFactory>.unmodifiable(pageFactories);

  final MiniAppManifest manifest;
  final Map<String, MiniPageFactory> pageFactories;
  final MiniAppAssets assets;
}

final class _VerifiedPackageAssets implements MiniAppAssets {
  const _VerifiedPackageAssets(this.package);

  final VerifiedMiniAppPackage package;

  @override
  Uint8List bytes(String path) => package.assetBytes(path);
}

final class _MiniPageContext implements MiniPageContext {
  _MiniPageContext({
    required this.appId,
    required this.version,
    required this.sessionId,
    required this.path,
    required Map<String, String> query,
    required this.navigator,
    required this.assets,
  }) : query = UnmodifiableMapView(Map<String, String>.of(query));

  @override
  final String appId;

  @override
  final String version;

  @override
  final String sessionId;

  @override
  final String path;

  @override
  final Map<String, String> query;

  @override
  final MiniAppNavigator navigator;

  @override
  final MiniAppAssets assets;
}
