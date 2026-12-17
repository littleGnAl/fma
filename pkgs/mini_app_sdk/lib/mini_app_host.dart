/// Host installation, release selection, package storage and DDM adapters.
///
/// Install [MiniAppHost] above the host Navigator. Mini-app business code
/// should use `package:mini_app_sdk/mini_app_sdk.dart`.
library;

export 'src/runtime/http_adapters.dart';
export 'src/runtime/errors.dart';
export 'src/runtime/location.dart';
export 'src/runtime/contracts.dart';
export 'src/sdk.dart'
    show
        MiniAppManager,
        MiniAppHost,
        MiniAppSplashWidgetBuilder,
        MiniAppSplashContext;
export 'src/runtime/preparation.dart' show MiniAppPreparationStage;
export 'src/runtime/package_manager.dart';
export 'src/runtime/package_store_io.dart';
export 'src/runtime/release.dart';
export 'src/runtime/release_cache.dart';
export 'src/runtime/release_store_io.dart';
