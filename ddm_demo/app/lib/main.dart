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
const miniAppHelloV1Version = String.fromEnvironment(
  'MINI_APP_HELLO_V1_VERSION',
  defaultValue: 'missing-v1-version',
);
const miniAppHelloV2Version = String.fromEnvironment(
  'MINI_APP_HELLO_V2_VERSION',
  defaultValue: 'missing-v2-version',
);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MiniAppMvpApp(
      baseUrl: miniAppBaseUrl,
      runtimeId: miniAppRuntimeId,
      developmentSigningKey: miniAppDevSigningKey,
      autorunSmoke: miniAppAutorunSmoke,
      smokeRunId: miniAppSmokeRunId,
      helloV1Version: miniAppHelloV1Version,
      helloV2Version: miniAppHelloV2Version,
    ),
  );
}
