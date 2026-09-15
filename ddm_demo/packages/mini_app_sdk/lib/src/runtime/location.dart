import 'dart:collection';

import 'errors.dart';

final class MiniAppLocation {
  MiniAppLocation._({
    required this.appId,
    required this.path,
    required Map<String, String> query,
  }) : query = UnmodifiableMapView(query);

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

  final String appId;
  final String path;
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
