/// The API shared by mini-app code and its host.
///
/// A dynamic entry point returns a [MiniAppFactory]. Use [MiniAppNavigator]
/// and [MiniAppComponent] within a session to open pages and embed components.
library;

export 'src/runtime/errors.dart';
export 'src/sdk.dart'
    show
        MiniApp,
        MiniAppFactory,
        MiniAppScope,
        MiniAppAssets,
        MiniPageContext,
        MiniPageFactory,
        MiniPageSharedComponentFactory,
        MiniAppLifecycleEvent,
        MiniAppLifecycleType,
        MiniAppNavigator,
        MiniAppComponent,
        MiniAppComponentErrorBuilder;
