import 'package:mini_app_example_shared/example_a.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return createExampleAFactory('v1');
}
