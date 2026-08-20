import 'package:flutter/widgets.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() => DynamicHelloWidget();

/// This class exists only in the bytecode module, not in the host app.
class DynamicHelloWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const Text('Hello from a dynamically loaded Flutter Widget.');
  }
}
