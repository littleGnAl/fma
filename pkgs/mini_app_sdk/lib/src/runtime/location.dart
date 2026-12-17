import 'dart:collection';

import 'errors.dart';
import 'route.dart';

/// A parsed `miniapp://appId/path?key=value` navigation target.
///
/// Pass [appId], [path], and [query] to the navigator to open the page.
final class MiniAppLocation {
  MiniAppLocation._({
    required this.appId,
    required this.path,
    required Map<String, String> query,
  }) : query = UnmodifiableMapView(query);

  /// Parses [value] into an App identifier, absolute route, and query values.
  ///
  /// Requires the `miniapp` scheme, a nonempty host, and a route beginning with
  /// `/`. Credentials, ports, fragments, duplicate query keys, empty path
  /// segments, dot segments, backslashes, and encoded path separators are
  /// rejected. A single slash is a valid root route.
  /// URI parsing and decoding follow Dart's [Uri] behavior.
  ///
  /// Throws [MiniAppException] with [MiniAppErrorCode.invalidArguments] when
  /// [value] is malformed or does not meet these requirements.
  factory MiniAppLocation.parse(String value) {
    try {
      final uri = Uri.parse(value);
      if (uri.scheme != 'miniapp' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasPort ||
          _unsafeTarget.hasMatch(value.split('?').first) ||
          !isValidRoute(uri.path) ||
          uri.hasFragment ||
          uri.queryParametersAll.values.any((values) => values.length != 1)) {
        throw const MiniAppException(
          code: MiniAppErrorCode.invalidArguments,
          message: 'Invalid mini-app location or duplicate query parameter.',
        );
      }
      return MiniAppLocation._(
        appId: uri.host,
        path: uri.path,
        query: uri.queryParameters,
      );
    } on FormatException catch (error) {
      throw MiniAppException(
        code: MiniAppErrorCode.invalidArguments,
        message: 'Invalid mini-app location.',
        cause: error,
      );
    }
  }

  /// The App identifier from the parsed URI host.
  final String appId;

  /// The absolute route path, without query or fragment.
  final String path;

  /// An unmodifiable map of decoded query names and values.
  final Map<String, String> query;
}

// Uri.parse normalizes dot segments and backslashes before exposing uri.path.
// Inspect the original target as well, leaving encoded query values alone.
final _unsafeTarget = RegExp(
  r'\\|%2f|%5c|/(?:\.|%2e){1,2}(?:/|$)',
  caseSensitive: false,
);
