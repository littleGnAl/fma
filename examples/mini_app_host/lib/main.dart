import 'package:flutter/material.dart';

import 'mini_app_mvp_app.dart';

const miniAppBaseUrl = String.fromEnvironment(
  'MINI_APP_BASE_URL',
  defaultValue: 'http://127.0.0.1:8088/',
);
const miniAppRuntimeId = String.fromEnvironment(
  'MINI_APP_RUNTIME_ID',
  defaultValue: 'missing-runtime-compatibility-id',
);
const miniAppDevSigningKey = String.fromEnvironment(
  'MINI_APP_DEV_SIGNING_KEY',
  defaultValue: 'missing-development-signing-key',
);
const miniAppAutorunSmoke = bool.fromEnvironment('MINI_APP_AUTORUN_SMOKE');
const miniAppSmokeRunId = String.fromEnvironment('MINI_APP_SMOKE_RUN_ID');
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MiniAppMvpApp(
      baseUrl: miniAppBaseUrl,
      runtimeId: miniAppRuntimeId,
      developmentSigningKey: miniAppDevSigningKey,
      autorunSmoke: miniAppAutorunSmoke,
      smokeRunId: miniAppSmokeRunId,
    ),
  );
}
