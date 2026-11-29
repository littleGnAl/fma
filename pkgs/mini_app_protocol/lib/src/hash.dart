import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Returns the lowercase hexadecimal SHA-256 digest of [bytes].
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Encodes JSON-compatible [value], sorting string map keys recursively.
///
/// List order is preserved. This encoding is specific to the protocol, not a
/// general JSON canonicalization standard. Unsupported values are handled by
/// [jsonEncode].
String canonicalJsonEncode(Object? value) => jsonEncode(_canonicalize(value));

Object? _canonicalize(Object? value) {
  if (value is Map<String, Object?>) {
    final keys = value.keys.toList()..sort();
    return <String, Object?>{
      for (final key in keys) key: _canonicalize(value[key]),
    };
  }
  if (value is List<Object?>) {
    return value.map(_canonicalize).toList(growable: false);
  }
  return value;
}
