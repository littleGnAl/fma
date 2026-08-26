import 'package:feature_mini_app_hello_shared/hello_mini_app.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return createHelloMiniAppInitializer('v2');
}
