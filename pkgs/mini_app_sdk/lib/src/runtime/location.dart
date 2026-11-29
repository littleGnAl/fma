import 'dart:collection';

import 'errors.dart';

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
  /// segments, and `.` or `..` path segments are rejected. `/` is valid.
  /// URI parsing and decoding follow Dart's [Uri] behavior.
  ///
  /// Throws [MiniAppException] with [MiniAppErrorCode.invalidArguments] when
  /// [value] is malformed or does not meet these requirements.
  factory MiniAppLocation.parse(String value) {
    final Uri uri;
    try {
      uri = Uri.parse(value);
    } on FormatException catch (error) {
      throw MiniAppException(
        code: MiniAppErrorCode.invalidArguments,
        message: 'Invalid mini-app location.',
        cause: error,
      );
    }
    if (uri.scheme != 'miniapp' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        !_isValidRoute(uri.path) ||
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
  }

  /// The App identifier from the parsed URI host.
  final String appId;

  /// The absolute route path, without query or fragment.
  final String path;

  /// An unmodifiable map of decoded query names and values.
  final Map<String, String> query;
}

bool _isValidRoute(String path) {
  if (path == '/') return true;
  if (!path.startsWith('/') || path.contains('\\')) {
    return false;
  }
  final segments = path.substring(1).split('/');
  return segments.isNotEmpty &&
      !segments.any(
        (segment) => segment.isEmpty || segment == '.' || segment == '..',
      );
}
