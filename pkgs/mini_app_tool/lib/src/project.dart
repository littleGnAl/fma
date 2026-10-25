import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

List<DynamicModuleConfiguration> loadModules(List<String> paths) {
  final modules = <DynamicModuleConfiguration>[];
  final names = <String>{};
  final directories = <String>{};
  for (final path in paths) {
    final package = BuildPackage.load(path);
    if (!names.add(package.name) ||
        !directories.add(package.directory.resolveSymbolicLinksSync())) {
      throw FormatException('Duplicate module package: ${package.name}');
    }
    modules.add(DynamicModuleConfiguration(package));
  }
  modules.sort((a, b) => a.package.name.compareTo(b.package.name));
  final prefixes = <String>{};
  final versions = <String>{};
  for (final module in modules) {
    if (!prefixes.add(module.libraryPrefix)) {
      throw FormatException(
        'Duplicate library prefix: ${module.libraryPrefix}',
      );
    }
    final app = module.miniApp;
    if (app == null) continue;
    if (!versions.add('${app.appId}/${module.version}')) {
      throw FormatException(
        'Duplicate mini-app version: ${app.appId}/${module.version}',
      );
    }
  }
  return modules;
}

final class BuildPackage {
  BuildPackage(this.directory, this.manifest)
    : name = requiredString(manifest, 'name'),
      configuration = manifest.containsKey('flutter_mini_app')
          ? stringMap(manifest['flutter_mini_app'], 'flutter_mini_app')
          : {} {
    if (!RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(name)) {
      throw FormatException('Invalid package name: $name');
    }
    for (final entry in const {
      'dynamic_module': 'module',
      'dynamic_module_host': 'host',
    }.entries) {
      if (manifest.containsKey(entry.key)) {
        throw FormatException(
          '$name: move ${entry.key} to flutter_mini_app.${entry.value}.',
        );
      }
    }
    checkKeys(configuration, {'module', 'host'});
  }

  factory BuildPackage.load(String path) {
    final directory = Directory(p.normalize(p.absolute(path)));
    return BuildPackage(
      directory,
      readYamlMap(File(p.join(directory.path, 'pubspec.yaml'))),
    );
  }

  final Directory directory;
  final Map<String, Object?> manifest;
  final Map<String, Object?> configuration;
  final String name;

  File get packageConfig {
    final local = File(
      p.join(directory.path, '.dart_tool/package_config.json'),
    );
    if (local.existsSync() || manifest['resolution'] != 'workspace')
      return local;
    var ancestor = directory.parent;
    while (true) {
      final file = File(
        p.join(ancestor.path, '.dart_tool/package_config.json'),
      );
      if (file.existsSync()) return file;
      if (ancestor.parent.path == ancestor.path) return local;
      ancestor = ancestor.parent;
    }
  }
}

final class HostConfiguration {
  HostConfiguration(this.package, {String? entrypoint, String? interface}) {
    final config = stringMap(
      package.configuration['host'],
      'flutter_mini_app.host',
    );
    checkKeys(config, {'entrypoint', 'interface', 'host_api_version'});
    this.entrypoint = existingFile(
      package.directory.path,
      entrypoint ?? requiredString(config, 'entrypoint'),
    );
    this.interface = existingFile(
      package.directory.path,
      interface ?? requiredString(config, 'interface'),
    );
    final api = config['host_api_version'];
    if (api != 2)
      throw const FormatException('This SDK requires host_api_version: 2.');
    hostApiVersion = api as int;
  }

  final BuildPackage package;
  late final File entrypoint;
  late final File interface;
  late final int hostApiVersion;
}

final class DynamicModuleConfiguration {
  DynamicModuleConfiguration(this.package) {
    final config = stringMap(
      package.configuration['module'],
      'flutter_mini_app.module',
    );
    checkKeys(config, {'entrypoint', 'mini_app'});
    entrypoint = existingFile(
      package.directory.path,
      requiredString(config, 'entrypoint'),
    );
    version = Version.parse(requiredString(package.manifest, 'version'));
    miniApp = config['mini_app'] == null
        ? null
        : MiniAppPackageConfiguration(
            package.directory,
            stringMap(config['mini_app'], 'flutter_mini_app.module.mini_app'),
          );
  }

  final BuildPackage package;
  late final File entrypoint;
  late final Version version;
  late final MiniAppPackageConfiguration? miniApp;

  String get libraryPrefix => miniApp == null
      ? 'ddm/${package.name}/$version'
      : 'miniapp/${miniApp!.appId}/$version/${miniApp!.buildId}';
  String get bytecodeFileName => '${package.name}.bytecode';

  Map<String, Object?> toJson(Directory base) => {
    'package': package.name,
    'directory': p.relative(package.directory.path, from: base.path),
    'entrypoint': p.relative(entrypoint.path, from: base.path),
    'version': version.toString(),
    'libraryPrefix': libraryPrefix,
    'bytecode': 'modules/$bytecodeFileName',
    if (miniApp case final app?)
      'miniApp': {
        'appId': app.appId,
        'buildId': app.buildId,
        'assets': app.assets.keys.toList(),
      },
  };
}

final class MiniAppPackageConfiguration {
  MiniAppPackageConfiguration(Directory directory, Map<String, Object?> config)
    : appId = requiredString(config, 'app_id'),
      buildId = requiredString(config, 'build_id') {
    checkKeys(config, {'app_id', 'build_id', 'assets'});
    final token = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
    if (!token.hasMatch(appId) || !token.hasMatch(buildId)) {
      throw const FormatException(
        'app_id/build_id must be safe identity tokens.',
      );
    }
    final declared = stringMap(
      config['assets'] ?? <String, Object?>{},
      'assets',
    );
    assets = {
      for (final entry in declared.entries)
        checkedRelativePath(entry.key): existingFile(
          directory.path,
          requiredString(declared, entry.key),
        ),
    };
  }

  final String appId;
  final String buildId;
  late final Map<String, File> assets;
}

Map<String, Object?> readYamlMap(File file) {
  if (!file.existsSync()) throw FormatException('File not found: ${file.path}');
  return stringMap(loadYaml(file.readAsStringSync()), file.path);
}

Map<String, Object?> stringMap(Object? value, String label) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw FormatException('$label must be a YAML mapping.');
  }
  return Map<String, Object?>.from(value);
}

String requiredString(Map<String, Object?> map, String name) {
  final value = map[name];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$name must be a non-empty string.');
  }
  return value;
}

void checkKeys(Map<String, Object?> map, Set<String> allowed) {
  final unexpected = map.keys.toSet().difference(allowed);
  if (unexpected.isNotEmpty)
    throw FormatException('Unknown configuration keys: $unexpected');
}

String checkedRelativePath(String value) {
  if (p.isAbsolute(value) ||
      value.contains('\\') ||
      value
          .split('/')
          .any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw FormatException('Expected a safe relative path: $value');
  }
  return value;
}

String containedPath(String root, String relative) {
  final path = p.normalize(p.join(root, checkedRelativePath(relative)));
  if (!p.isWithin(root, path))
    throw FormatException('Path escapes its package: $relative');
  return path;
}

File existingFile(String root, String relative) {
  final file = File(containedPath(root, relative));
  if (!file.existsSync()) throw FormatException('File not found: ${file.path}');
  final actualRoot = Directory(root).resolveSymbolicLinksSync();
  if (!p.isWithin(actualRoot, file.resolveSymbolicLinksSync())) {
    throw FormatException('File points outside its package: ${file.path}');
  }
  return file;
}
