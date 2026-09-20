import 'package:host_api/host_api.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  const left = 6;
  const right = 7;
  const result = left * right;

  return (ModuleRegistry registry) {
    registry.registerMessage(
      'feature_math',
      'Dynamic calculation: $left × $right = $result',
    );
  };
}
