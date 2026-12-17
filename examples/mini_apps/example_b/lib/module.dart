import 'package:mini_app_example_shared/example_b.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => createExampleBFactory();
