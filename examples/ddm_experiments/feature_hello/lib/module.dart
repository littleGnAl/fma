import 'package:host_api/host_api.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return (ModuleRegistry registry) {
    registry.registerMessage(
      'feature_hello',
      'Hello from dynamically loaded Dart bytecode.',
    );
  };
}
