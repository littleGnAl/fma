/// Signed `.fma` archives, version catalogs and published release metadata.
///
/// The build tool, release server and SDK share these wire formats. The
/// archive schema and [miniAppHostApiVersion] evolve independently.
library;

export 'src/hash.dart';
export 'src/manifest.dart';
export 'src/package.dart';
export 'src/release_metadata.dart';
export 'src/signature.dart';
export 'src/version.dart';
