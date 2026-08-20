import 'package:dynamic_modules/dynamic_modules.dart';
import 'package:flutter/services.dart';
import 'package:host_api/material_no_icons.dart';

import 'demo_app.dart';

void main() {
  runApp(
    const DdmDemoApp(
      moduleLoader: _loadBytecodeModules,
      loadButtonLabel: 'Load bytecode modules',
    ),
  );
}

Future<List<Object?>> _loadBytecodeModules() async {
  const moduleAssets = <String>[
    'assets/ddm/feature_hello.bytecode',
    'assets/ddm/feature_math.bytecode',
    'assets/ddm/feature_widget.bytecode',
  ];
  final results = <Object?>[];
  for (final asset in moduleAssets) {
    final data = await rootBundle.load(asset);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    results.add(await loadModuleFromBytes(bytes));
  }
  return results;
}
