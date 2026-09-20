import 'package:feature_hello/module.dart' as feature_hello;
import 'package:feature_math/module.dart' as feature_math;
import 'package:feature_widget/module.dart' as feature_widget;
import 'package:flutter/material.dart';

import 'demo_app.dart';

void main() {
  runApp(
    const DdmDemoApp(
      moduleLoader: _loadStaticallyLinkedModules,
      loadButtonLabel: 'Load statically linked modules',
    ),
  );
}

Future<List<Object?>> _loadStaticallyLinkedModules() async {
  return <Object?>[
    feature_hello.dynamicModuleEntrypoint(),
    feature_math.dynamicModuleEntrypoint(),
    feature_widget.dynamicModuleEntrypoint(),
  ];
}
