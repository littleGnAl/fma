import 'package:dynamic_modules/dynamic_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'demo_app.dart';

void main() {
  runApp(
    const DdmDemoApp(
      moduleLoader: _loadBundledModules,
      loadButtonLabel: 'Load dynamic modules',
    ),
  );
}

Future<List<Object?>> _loadBundledModules() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final paths =
      manifest
          .listAssets()
          .where(
            (path) =>
                path.startsWith('assets/ddm/') && path.endsWith('.bytecode'),
          )
          .toList()
        ..sort();
  final results = <Object?>[];
  for (final path in paths) {
    final data = await rootBundle.load(path);
    results.add(
      loadModuleFromBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ),
    );
  }
  return results;
}
