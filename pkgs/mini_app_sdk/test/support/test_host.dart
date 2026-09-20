import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

Future<MiniAppNavigator> pumpHost(
  WidgetTester tester,
  MiniAppManager manager,
) async {
  final key = GlobalKey<NavigatorState>();
  late MiniAppNavigator navigator;
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: key,
      builder: (context, child) =>
          MiniAppHost(manager: manager, navigatorKey: key, child: child!),
      home: Builder(
        builder: (context) {
          navigator = MiniAppNavigator.of(context);
          return const Text('Host');
        },
      ),
    ),
  );
  return navigator;
}

Future<void> closeHost(WidgetTester tester, MiniAppManager manager) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await manager.close();
}
