import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_sdk/mini_app_host.dart';

import 'demo_home.dart';
import 'demo_splash.dart';

class MiniAppMvpApp extends StatefulWidget {
  const MiniAppMvpApp({
    required this.baseUrl,
    required this.runtimeId,
    required this.developmentSigningKey,
    required this.autorunSmoke,
    required this.smokeRunId,
    super.key,
  });

  final String baseUrl;
  final String runtimeId;
  final String developmentSigningKey;
  final bool autorunSmoke;
  final String smokeRunId;

  @override
  State<MiniAppMvpApp> createState() => _MiniAppMvpAppState();
}

class _MiniAppMvpAppState extends State<MiniAppMvpApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final MiniAppManager _manager;

  @override
  void initState() {
    super.initState();
    _manager = MiniAppManager.http(
      baseUri: Uri.parse(widget.baseUrl),
      runtimeId: widget.runtimeId,
      cacheDirectory: Directory(
        '${Directory.systemTemp.path}/flutter_ddm_mini_app_mvp/'
        '${widget.smokeRunId.isEmpty ? 'manual' : widget.smokeRunId}',
      ),
      verifier: DevHmacManifestSigner(
        utf8.encode(widget.developmentSigningKey),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    navigatorKey: _navigatorKey,
    title: 'MiniApp Example',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff365fd9)),
      scaffoldBackgroundColor: const Color(0xfff5f6f9),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xff365fd9),
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xff4d638a),
          backgroundColor: Colors.white,
          minimumSize: const Size(0, 42),
          side: const BorderSide(color: Color(0xffdce3ef)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xfffcfcfd),
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Color(0xff202b3d),
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    builder: (context, child) => MiniAppHost(
      manager: _manager,
      navigatorKey: _navigatorKey,
      splashWidgetBuilder: (context, splash) => DemoSplash(splash: splash),
      child: child!,
    ),
    home: DemoHome(
      autorunSmoke: widget.autorunSmoke,
      smokeRunId: widget.smokeRunId,
    ),
  );

  @override
  void dispose() {
    unawaited(_manager.close());
    super.dispose();
  }
}
