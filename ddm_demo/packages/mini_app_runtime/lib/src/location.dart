import 'dart:collection';

final class MiniAppLocation {
  MiniAppLocation._({
    required this.appId,
    required this.path,
    required Map<String, String> query,
  }) : query = UnmodifiableMapView(query);

  factory MiniAppLocation.parse(String value) {
    final uri = Uri.parse(value);
    if (uri.scheme != 'miniapp' ||
        uri.host.isEmpty ||
        !_isValidRoute(uri.path) ||
        uri.fragment.isNotEmpty) {
      throw FormatException('Invalid mini-app location: $value');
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
  if (!path.startsWith('/') || path.contains('\\')) {
    return false;
  }
  final segments = path.substring(1).split('/');
  return segments.isNotEmpty &&
      !segments.any(
        (segment) => segment.isEmpty || segment == '.' || segment == '..',
      );
}
