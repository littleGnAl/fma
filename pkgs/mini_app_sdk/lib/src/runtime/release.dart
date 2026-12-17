/// Describes an App package selected for a host runtime.
///
/// The package manager and runtime validate the package before use.
final class MiniAppRelease {
  /// Creates release metadata without validating the supplied fields.
  const MiniAppRelease({
    required this.appId,
    required this.version,
    required this.buildId,
    required this.runtimeId,
    required this.packageUri,
    required this.packageSha256,
    required this.packageSize,
  });

  /// The stable identifier of the mini-app.
  final String appId;

  /// The application version declared by this package.
  final String version;

  /// The build identifier that distinguishes packages with the same version.
  final String buildId;

  /// The identifier of the host runtime required by the package.
  final String runtimeId;

  /// The download location of the complete `.fma` archive.
  final Uri packageUri;

  /// The expected SHA-256 digest of the complete package, in hexadecimal.
  final String packageSha256;

  /// The expected download size of the complete package, in bytes.
  final int packageSize;

  /// The cache key combining runtime, App, version, build, and package hash.
  String get cacheKey => '$runtimeId/$appId/$version/$buildId/$packageSha256';
}
