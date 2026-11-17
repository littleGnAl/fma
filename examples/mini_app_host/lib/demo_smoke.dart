import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

// The shell harness controls the real server and restarts this process for each
// phase. The app only drives and checks mounted SDK pages and components.
Future<void> runDemoSmoke({
  required MiniAppNavigator navigator,
  required String runId,
}) async {
  var phase = 'missing-phase';
  try {
    final configuration = jsonDecode(
      await File('${Directory.systemTemp.path}/mini_app_smoke.json')
          .readAsString(),
    ) as Map<String, dynamic>;
    String requiredValue(String name) {
      final value = configuration[name];
      if (value is! String || value.isEmpty) {
        throw StateError('Missing smoke configuration: $name');
      }
      return value;
    }

    phase = requiredValue('phase');
    final version = requiredValue('version');
    final codeVersion = requiredValue('codeVersion');
    final exampleBVersion = requiredValue('exampleBVersion');
    final result = await navigator
        .push<Map<String, Object?>>(
          '/home',
          appId: 'example_a',
          args: const {'smokeRoute': true, 'detailTrips': 2},
        )
        .timeout(const Duration(seconds: 45));
    final component = result?['componentDetail'];
    if (result == null ||
        result['version'] != version ||
        result['codeVersion'] != codeVersion ||
        result['asset'] != 'Packaged asset from Example A $codeVersion\n' ||
        result['detailResult'] != 'Hello, MiniApp.' ||
        result['crossAppColor'] != 'Orange' ||
        result['trips'] != 2 ||
        result['componentVersion'] != exampleBVersion ||
        component is! Map ||
        component['appId'] != 'example_b' ||
        component['version'] != exampleBVersion ||
        component['codeVersion'] != 'example_b-v1' ||
        component['asset'] != 'Example B resources: Blue, Green, Orange\n') {
      throw StateError('Unexpected SDK result: ${jsonEncode(result)}');
    }
    debugPrint(
      'MINI_APP_MVP_SMOKE_PASS run=$runId phase=$phase '
      'version=$version code=$codeVersion detail_return=true cross_app=true '
      'shared_component=true provider_navigation=true assets_verified=true',
    );
  } on Object catch (error) {
    debugPrint('MINI_APP_MVP_SMOKE_FAIL run=$runId phase=$phase error=$error');
    rethrow;
  }
}
