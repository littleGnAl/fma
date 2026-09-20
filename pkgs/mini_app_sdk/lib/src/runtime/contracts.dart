import 'dart:typed_data';

import 'release.dart';

abstract interface class MiniAppReleaseCatalog {
  Future<MiniAppRelease> resolve(String appId, String runtimeId);
  Future<void> promote(MiniAppRelease release);
}

abstract interface class MiniAppDdmRuntime {
  Future<Object?> load(Uint8List bytecode);
}

enum MiniAppDdmLoadState { notEnteredVm, mayHaveEnteredVm }

final class MiniAppDdmLoadException implements Exception {
  const MiniAppDdmLoadException({required this.state, required this.message});
  final MiniAppDdmLoadState state;
  final String message;
  @override
  String toString() => 'MiniAppDdmLoadException($state): $message';
}
