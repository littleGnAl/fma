import 'package:crypto/crypto.dart';

abstract interface class ManifestSigner {
  List<int> sign(List<int> manifestBytes);
}

abstract interface class ManifestVerifier {
  bool verify(List<int> manifestBytes, List<int> signature);
}

/// Development-only symmetric signer for the local MVP.
///
/// Production packages should use an asymmetric signer whose private key never
/// ships in the host application.
final class DevHmacManifestSigner implements ManifestSigner, ManifestVerifier {
  DevHmacManifestSigner(List<int> key) : _key = List<int>.unmodifiable(key);

  final List<int> _key;

  @override
  List<int> sign(List<int> manifestBytes) =>
      Hmac(sha256, _key).convert(manifestBytes).bytes;

  @override
  bool verify(List<int> manifestBytes, List<int> signature) {
    final expected = sign(manifestBytes);
    if (expected.length != signature.length) {
      return false;
    }
    var difference = 0;
    for (var index = 0; index < expected.length; index += 1) {
      difference |= expected[index] ^ signature[index];
    }
    return difference == 0;
  }
}
