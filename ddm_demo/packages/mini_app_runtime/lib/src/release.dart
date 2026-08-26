final class MiniAppRelease {
  const MiniAppRelease({
    required this.appId,
    required this.version,
    required this.buildId,
    required this.runtimeId,
    required this.packageUri,
    required this.packageSha256,
    required this.packageSize,
  });

  final String appId;
  final String version;
  final String buildId;
  final String runtimeId;
  final Uri packageUri;
  final String packageSha256;
  final int packageSize;

  String get cacheKey => '$runtimeId/$appId/$version/$buildId/$packageSha256';
}
