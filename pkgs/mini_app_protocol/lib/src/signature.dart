import 'package:crypto/crypto.dart';

/// Signs the exact UTF-8 manifest bytes stored in a package.
abstract interface class ManifestSigner {
  /// Returns the signature bytes to store as `manifest.sig`.
  ///
  /// [manifestBytes] is the canonical JSON manifest encoded as UTF-8. The
  /// package format does not prescribe the signature algorithm or key storage.
  List<int> sign(List<int> manifestBytes);
}

/// Verifies a package manifest before its declarations are trusted.
abstract interface class ManifestVerifier {
  /// Returns whether [signature] authenticates the exact [manifestBytes].
  ///
  /// Implementations must use the same algorithm and corresponding verification
  /// key as the signer. Payload integrity and runtime checks are separate.
  bool verify(List<int> manifestBytes, List<int> signature);
}

/// Symmetric signer and verifier for local development only.
///
/// Production packages should use an asymmetric signer whose private key never
/// ships in the host application.
final class DevHmacManifestSigner implements ManifestSigner, ManifestVerifier {
  /// Creates an HMAC-SHA256 signer and verifier with an immutable copy of [key].
  DevHmacManifestSigner(List<int> key) : _key = List<int>.unmodifiable(key);

  final List<int> _key;

  /// Computes a 32-byte HMAC-SHA256 signature over [manifestBytes].
  @override
  List<int> sign(List<int> manifestBytes) =>
      Hmac(sha256, _key).convert(manifestBytes).bytes;

  /// Compares [signature] with the HMAC-SHA256 of [manifestBytes].
  ///
  /// Returns `false` for a length mismatch. Otherwise, compares every byte
  /// without returning early on a difference.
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
