// Vendored from dart-lang/sdk at c3c8164fe3982662b1118c56911e739644bcdcfe.
import 'dart:typed_data' show Uint8List;

import 'dart:_internal' as internal;

/// Loads a dynamic module from [uri] and executes its annotated entry point.
Future<Object?> loadModuleFromUri(Uri uri) =>
    internal.loadDynamicModule(uri: uri);

/// Loads a dynamic module from [bytes] and executes its annotated entry point.
Future<Object?> loadModuleFromBytes(Uint8List bytes) =>
    internal.loadDynamicModule(bytes: bytes);
