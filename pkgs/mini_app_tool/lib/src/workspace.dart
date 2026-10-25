import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

final class BuildWorkspace {
  BuildWorkspace._(this.root, this.packages);

  factory BuildWorkspace.load(String path) {
    final root = Directory(p.normalize(p.absolute(path)));
    final manifest = readYamlMap(File(p.join(root.path, 'pubspec.yaml')));
    final members = manifest['workspace'];
    if (members is! List || members.isEmpty) {
      throw const FormatException(
        'The workspace pubspec must list its members.',
      );
    }
    final packages = <WorkspacePackage>[];
    final names = <String>{};
    final directories = <String>{};
    for (final member in members) {
      if (member is! String || member.contains('*')) {
        throw const FormatException('Use explicit workspace member paths.');
      }
      final directory = Directory(containedPath(root.path, member));
      final package = WorkspacePackage(
        directory,
        readYamlMap(File(p.join(directory.path, 'pubspec.yaml'))),
      );
      if (!names.add(package.name) || !directories.add(directory.path)) {
        throw FormatException('Duplicate workspace package: ${package.name}');
      }
      packages.add(package);
    }
    return BuildWorkspace._(root, packages);
  }

  final Directory root;
  final List<WorkspacePackage> packages;

  HostConfiguration host(String path, {String? entrypoint, String? interface}) {
    final absolute = p.normalize(p.absolute(root.path, path));
    final matches = packages.where(
      (package) => package.directory.path == absolute,
    );
    if (matches.length != 1) {
      throw FormatException('Host must be a workspace package: $path');
    }
    return HostConfiguration(
      matches.single,
      entrypoint: entrypoint,
      interface: interface,
    );
  }

  List<DynamicModuleConfiguration> modules(Set<String> groups) {
    final modules = <DynamicModuleConfiguration>[];
    final availableGroups = <String>{};
    for (final package in packages) {
      if (!package.configuration.containsKey('module')) continue;
      final module = DynamicModuleConfiguration(package);
      availableGroups.add(module.group);
      if (groups.isEmpty || groups.contains(module.group)) modules.add(module);
    }
    final missingGroups = groups.difference(availableGroups);
    if (missingGroups.isNotEmpty) {
      throw FormatException('Unknown dynamic module groups: $missingGroups');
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
}

final class WorkspacePackage {
  WorkspacePackage(this.directory, this.manifest)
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
    checkKeys(configuration, {'module', 'host', 'dev_repository'});
    if (configuration.containsKey('dev_repository') &&
        !configuration.containsKey('host')) {
      throw FormatException(
        '$name: dev_repository requires flutter_mini_app.host in the same pubspec.',
      );
    }
  }

  final Directory directory;
  final Map<String, Object?> manifest;
  final Map<String, Object?> configuration;
  final String name;
}

final class HostConfiguration {
  HostConfiguration(this.package, {String? entrypoint, String? interface}) {
    final config = stringMap(
      package.configuration['host'],
      'flutter_mini_app.host',
    );
    checkKeys(config, {
      'entrypoint',
      'interface',
      'groups',
      'host_api_version',
    });
    this.entrypoint = existingFile(
      package.directory.path,
      entrypoint ?? requiredString(config, 'entrypoint'),
    );
    this.interface = existingFile(
      package.directory.path,
      interface ?? requiredString(config, 'interface'),
    );
    final values = config['groups'] ?? const <String>[];
    if (values is! List ||
        values.any((value) => value is! String || value.isEmpty)) {
      throw const FormatException(
        'Host groups must be a list of non-empty strings.',
      );
    }
    groups = values.cast<String>().toSet();
    final api = config['host_api_version'];
    if (api != 2)
      throw const FormatException('This SDK requires host_api_version: 2.');
    hostApiVersion = api as int;
    final repository = package.configuration.containsKey('dev_repository')
        ? stringMap(
            package.configuration['dev_repository'],
            'flutter_mini_app.dev_repository',
          )
        : <String, Object?>{};
    checkKeys(repository, {'initial_versions'});
    final versions = repository.containsKey('initial_versions')
        ? stringMap(repository['initial_versions'], 'initial_versions')
        : <String, Object?>{};
    devRepositoryInitialVersions = {
      for (final appId in versions.keys)
        appId: Version.parse(requiredString(versions, appId)).toString(),
    };
  }

  final WorkspacePackage package;
  late final File entrypoint;
  late final File interface;
  late final Set<String> groups;
  late final int hostApiVersion;
  late final Map<String, String> devRepositoryInitialVersions;
}

final class DynamicModuleConfiguration {
  DynamicModuleConfiguration(this.package) {
    final config = stringMap(
      package.configuration['module'],
      'flutter_mini_app.module',
    );
    checkKeys(config, {'entrypoint', 'group', 'mini_app'});
    entrypoint = existingFile(
      package.directory.path,
      requiredString(config, 'entrypoint'),
    );
    group = requiredString(config, 'group');
    version = Version.parse(requiredString(package.manifest, 'version'));
    miniApp = config['mini_app'] == null
        ? null
        : MiniAppPackageConfiguration(
            package.directory,
            stringMap(config['mini_app'], 'flutter_mini_app.module.mini_app'),
          );
  }

  final WorkspacePackage package;
  late final File entrypoint;
  late final String group;
  late final Version version;
  late final MiniAppPackageConfiguration? miniApp;

  String get libraryPrefix => miniApp == null
      ? 'ddm/${package.name}/$version'
      : 'miniapp/${miniApp!.appId}/$version/${miniApp!.buildId}';
  String get bytecodeFileName => '${package.name}.bytecode';

  Map<String, Object?> toJson(Directory workspace) => {
    'package': package.name,
    'directory': p.relative(package.directory.path, from: workspace.path),
    'entrypoint': p.relative(entrypoint.path, from: workspace.path),
    'group': group,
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
    if (config.containsKey('initial')) {
      throw const FormatException(
        'Move initial to flutter_mini_app.dev_repository.initial_versions '
        'in the host pubspec, using app_id: version.',
      );
    }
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
