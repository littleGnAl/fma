import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_tool/mini_app_tool.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late _Workspace workspace;

  setUp(() => workspace = _Workspace());
  tearDown(() => workspace.root.deleteSync(recursive: true));

  test('build rejects the removed group option', () async {
    workspace.addModule('weather');

    final result = await workspace.run([
      'build',
      '--host',
      'host',
      '--group',
      'apps,appz',
      '--dry-run',
    ]);

    expect(result.code, 1);
    expect(result.errors, contains('Could not find an option named "--group"'));
    expect(
      workspace.file('build/mini_apps/test_host/debug/build.json').existsSync(),
      isFalse,
    );
  });

  test(
    'list discovers all marked workspace packages for the single host',
    () async {
      workspace.addModule('weather');
      workspace.addModule('calculator');
      workspace.addModule('shared', marked: false);
      workspace.write(
        'build/ignored/pubspec.yaml',
        jsonEncode({
          'name': 'ignored',
          'version': '1.0.0',
          'flutter_mini_app': {
            'module': {'entrypoint': 'lib/module.dart'},
          },
        }),
      );

      final all = await workspace.run(['list']);
      expect(all.code, 0, reason: all.errors);
      expect(_packages(all.output), ['calculator', 'weather']);

      final selected = await workspace.run(['list', '--host', 'host']);
      expect(selected.code, 0, reason: selected.errors);
      expect(_packages(selected.output), ['calculator', 'weather']);
      for (final module
          in (jsonDecode(selected.output) as Map)['modules'] as List) {
        expect((module as Map).containsKey('group'), isFalse);
      }
    },
  );

  for (final obsolete in [
    (
      directory: 'modules/weather',
      section: 'module',
      key: 'group',
      value: 'apps',
    ),
    (directory: 'host', section: 'host', key: 'groups', value: ['apps']),
  ]) {
    test(
      'build rejects obsolete ${obsolete.section}.${obsolete.key}',
      () async {
        workspace.addModule('weather');
        workspace.editPubspec(obsolete.directory, (pubspec) {
          ((pubspec['flutter_mini_app'] as Map)[obsolete.section]
                  as Map)[obsolete.key] =
              obsolete.value;
        });
        final result = await workspace.run([
          'build',
          '--host',
          'host',
          '--dry-run',
        ]);
        expect(result.code, 1);
        expect(
          result.errors,
          contains('Unknown configuration keys: {${obsolete.key}}'),
        );
      },
    );
  }

  test(
    'a single-host workspace can use a pinned archive outside its root',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      final flutterRoot = Directory(p.join(workspace.root.path, 'flutter'))
          .resolveSymbolicLinksSync();

      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--flutter-root',
        flutterRoot,
      ]);

      expect(result.code, 0, reason: result.errors);
      expect(
        workspace
            .file('build/mini_apps/test_host/debug/modules/weather.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a newly marked package is compiled when rebuilding a schema-1 output',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      final first = await workspace.run(['build', '--host', 'host']);
      expect(first.code, 0, reason: first.errors);
      expect(
        workspace
            .file('build/mini_apps/test_host/debug/modules/weather.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
      final inventory = workspace.file(
        'build/mini_apps/test_host/debug/build.json',
      );
      final previous = jsonDecode(inventory.readAsStringSync()) as Map;
      previous['schemaVersion'] = 1;
      inventory.writeAsStringSync(jsonEncode(previous));

      workspace.addModule('calendar');
      workspace.writePackageConfig();
      final second = await workspace.run(['build', '--host', 'host']);
      expect(second.code, 0, reason: second.errors);
      expect(
        _packages(
          workspace
              .file('build/mini_apps/test_host/debug/build.json')
              .readAsStringSync(),
        ),
        ['calendar', 'weather'],
      );
      expect(
        (jsonDecode(inventory.readAsStringSync()) as Map)['schemaVersion'],
        2,
      );
      expect(
        workspace
            .file('build/mini_apps/test_host/debug/modules/calendar.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('dry-run describes package-owned identity and assets without writing output', () async {
    workspace.addModule(
      'weather',
      miniApp: {
        'app_id': 'forecast',
        'build_id': 'release.7',
        'assets': {'notice.txt': 'assets/notice.txt'},
      },
    );
    workspace.write('modules/weather/assets/notice.txt', 'Cloudy today');

    final result = await workspace.run([
      'build',
      '--host',
      'host',
      '--dry-run',
    ]);
    expect(result.code, 0, reason: result.errors);
    final inventory = jsonDecode(result.output) as Map;
    final module = (inventory['modules'] as List).single as Map;
    expect(module['version'], '1.2.3');
    expect(module['libraryPrefix'], 'miniapp/forecast/1.2.3/release.7');
    expect((module['miniApp'] as Map)['assets'], ['notice.txt']);
    expect(
      Directory(p.join(workspace.root.path, 'build')).existsSync(),
      isFalse,
    );
  });

  test('development repository selects an initial version independently of modules', () async {
    final app = {'app_id': 'forecast', 'build_id': 'release.7'};
    workspace.addModule('weather_old', version: '1.2.0', miniApp: app);
    workspace.addModule('weather_new', version: '1.10.0', miniApp: app);
    workspace.setDevRepository({
      'initial_versions': {'forecast': '1.10.0'},
    });

    final plan = await workspace.run(['build', '--host', 'host', '--dry-run']);
    expect(plan.code, 0, reason: plan.errors);
    final inventory = jsonDecode(plan.output) as Map;
    expect(inventory['devRepository'], {
      'initialVersions': {'forecast': '1.10.0'},
    });
    for (final module in inventory['modules'] as List) {
      expect((module['miniApp'] as Map).containsKey('initial'), isFalse);
    }

    await workspace.usePinnedToolchain();
    final result = await workspace.run(
      ['build', '--host', 'host'],
      environment: {'MINI_APP_DEV_SIGNING_KEY': 'test-only-signing-key'},
    );
    expect(result.code, 0, reason: result.errors);
    final catalog = jsonDecode(
      workspace
          .file(
            'build/mini_apps/test_host/debug/repository/releases/forecast.versions.json',
          )
          .readAsStringSync(),
    ) as Map;
    expect(catalog['initialActiveVersion'], '1.10.0');
    expect((catalog['releases'] as Map).keys, containsAll(['1.2.0', '1.10.0']));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'unspecified Apps start at their lowest selected semantic version',
    () async {
      final app = {'app_id': 'forecast', 'build_id': 'release.7'};
      workspace.addModule('weather_new', version: '1.10.0', miniApp: app);
      workspace.addModule('weather_old', version: '1.2.0', miniApp: app);
      workspace.addModule(
        'calendar',
        miniApp: {'app_id': 'calendar', 'build_id': 'release.1'},
      );

      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--dry-run',
      ]);

      expect(result.code, 0, reason: result.errors);
      expect((jsonDecode(result.output) as Map)['devRepository'], {
        'initialVersions': {'forecast': '1.2.0', 'calendar': '1.2.3'},
      });
    },
  );

  for (final initial in [
    {'missing_app': '1.2.3'},
    {'forecast': '9.9.9'},
  ]) {
    test('build rejects unavailable initial versions: $initial', () async {
      final app = {'app_id': 'forecast', 'build_id': 'release.1'};
      workspace.addModule('weather', miniApp: app);
      workspace.setDevRepository({'initial_versions': initial});

      for (final suffix in [
        <String>['--dry-run'],
        <String>[],
      ]) {
        final result = await workspace.run([
          'build',
          '--host',
          'host',
          ...suffix,
        ]);
        expect(result.code, 1);
        expect(
          result.errors,
          contains('not a packaged App version in this workspace'),
        );
      }
      expect(
        Directory(p.join(workspace.root.path, 'build')).existsSync(),
        isFalse,
      );
    });
  }

  for (final configuration in [
    null,
    {'initial_version': '1.2.3'},
    {'initial_versions': null},
    {
      'initial_versions': ['forecast'],
    },
    {
      'initial_versions': {'forecast': true},
    },
    {
      'initial_versions': {'forecast': 'latest'},
    },
  ]) {
    test(
      'build rejects malformed development repository: $configuration',
      () async {
        workspace.addModule('weather');
        workspace.setDevRepository(configuration);
        final result = await workspace.run([
          'build',
          '--host',
          'host',
          '--dry-run',
        ]);
        expect(result.code, 1);
        expect(
          Directory(p.join(workspace.root.path, 'build')).existsSync(),
          isFalse,
        );
      },
    );
  }

  for (final migration in [
    (
      directory: 'modules/weather',
      legacy: 'dynamic_module',
      replacement: 'module',
    ),
    (directory: 'host', legacy: 'dynamic_module_host', replacement: 'host'),
  ]) {
    for (final keepNew in [false, true]) {
      test(
        'legacy ${migration.legacy} is rejected, mixed with new config: $keepNew',
        () async {
          workspace.addModule('weather');
          workspace.editPubspec(migration.directory, (pubspec) {
            final namespace = pubspec['flutter_mini_app'] as Map;
            pubspec[migration.legacy] = namespace[migration.replacement];
            if (!keepNew) pubspec.remove('flutter_mini_app');
          });

          final result = await workspace.run(['list']);
          expect(result.code, 1);
          expect(
            result.errors,
            contains('flutter_mini_app.${migration.replacement}'),
          );
        },
      );
    }
  }

  test(
    'module initial flag directs migration to the host development repository',
    () async {
      workspace.addModule(
        'weather',
        miniApp: {
          'app_id': 'forecast',
          'build_id': 'release.1',
          'initial': true,
        },
      );
      final result = await workspace.run(['list']);
      expect(result.code, 1);
      expect(
        result.errors,
        contains('flutter_mini_app.dev_repository.initial_versions'),
      );
    },
  );

  test('development repository configuration requires a host', () async {
    workspace.addModule('weather');
    workspace.editPubspec('modules/weather', (pubspec) {
      (pubspec['flutter_mini_app'] as Map)['dev_repository'] = {};
    });
    final result = await workspace.run(['list']);
    expect(result.code, 1);
    expect(result.errors, contains('requires flutter_mini_app.host'));
  });

  for (final configuration in [
    null,
    'enabled',
    {'modul': {}},
  ]) {
    test(
      'list rejects malformed flutter_mini_app namespace: $configuration',
      () async {
        workspace.addModule('weather');
        workspace.editPubspec('modules/weather', (pubspec) {
          pubspec['flutter_mini_app'] = configuration;
        });
        final result = await workspace.run(['list']);
        expect(result.code, 1);
      },
    );
  }

  test(
    'build packages another App identity and its declared resource',
    () async {
      workspace.addModule(
        'weather',
        miniApp: {
          'app_id': 'forecast',
          'build_id': 'release.7',
          'assets': {'notice.txt': 'assets/notice.txt'},
        },
      );
      workspace.write('modules/weather/assets/notice.txt', 'Cloudy today');
      await workspace.usePinnedToolchain();

      final result = await workspace.run(
        ['build', '--host', 'host'],
        environment: {'MINI_APP_DEV_SIGNING_KEY': 'test-only-signing-key'},
      );
      expect(result.code, 0, reason: result.errors);
      final output = 'build/mini_apps/test_host/debug';
      final catalogFile = workspace.file(
        '$output/repository/releases/forecast.versions.json',
      );
      final catalog = jsonDecode(catalogFile.readAsStringSync()) as Map;
      final release = (catalog['releases'] as Map)['1.2.3'] as Map;
      final bytes = File.fromUri(
        catalogFile.uri.resolve(release['packageUrl'] as String),
      ).readAsBytesSync();
      final verified =
          MiniAppPackageVerifier(
            verifier: DevHmacManifestSigner(
              utf8.encode('test-only-signing-key'),
            ),
            expectedRuntimeId: workspace
                .file('$output/runtime_id')
                .readAsStringSync()
                .trim(),
          ).verify(
            bytes,
            expectedPackageSha256: release['packageSha256'] as String,
          );
      expect(verified.manifest.appId, 'forecast');
      expect(verified.manifest.version, '1.2.3');
      expect(verified.manifest.buildId, 'release.7');
      expect(
        verified.manifest.modules['main']!.libraryPrefix,
        'miniapp/forecast/1.2.3/release.7',
      );
      expect(utf8.decode(verified.assetBytes('notice.txt')), 'Cloudy today');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('a failed compiler run preserves the last successful build', () async {
    workspace.addModule('weather');
    await workspace.usePinnedToolchain();
    final first = await workspace.run(['build', '--host', 'host']);
    expect(first.code, 0, reason: first.errors);
    final inventory = workspace.file(
      'build/mini_apps/test_host/debug/build.json',
    );
    final original = inventory.readAsStringSync();

    workspace.addModule('broken');
    workspace.write(
      'modules/broken/lib/module.dart',
      'This is not valid Dart.',
    );
    workspace.writePackageConfig();
    final failed = await workspace.run(['build', '--host', 'host']);
    expect(failed.code, 1);
    expect(failed.errors, contains('broken'));
    expect(inventory.readAsStringSync(), original);
    expect(
      workspace
          .file('build/mini_apps/test_host/debug/modules/broken.bytecode')
          .existsSync(),
      isFalse,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('build refuses to replace a directory not owned by the tool', () async {
    workspace.addModule('weather');
    await workspace.usePinnedToolchain();
    workspace.write('build/custom/keep.txt', 'user-owned');

    final result = await workspace.run([
      'build',
      '--host',
      'host',
      '--output',
      'build/custom',
    ]);
    expect(result.code, 1);
    expect(result.errors, contains('Refusing to replace'));
    expect(
      workspace.file('build/custom/keep.txt').readAsStringSync(),
      'user-owned',
    );
  });

  test(
    'build cannot escape the build directory through a parent symlink',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      Directory(p.join(workspace.root.path, 'build')).createSync();
      Link(p.join(workspace.root.path, 'build', 'redirect'))
          .createSync(p.join(workspace.root.path, 'host'));

      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--output',
        'build/redirect/generated',
      ]);

      expect(result.code, 1);
      expect(workspace.file('host/generated/build.json').existsSync(), isFalse);
    },
  );

  test('build rejects two declarations for the same App version', () async {
    final app = {'app_id': 'forecast', 'build_id': 'release.1'};
    workspace.addModule('weather', miniApp: app);
    workspace.addModule('weather_copy', miniApp: app);

    final result = await workspace.run([
      'build',
      '--host',
      'host',
      '--dry-run',
    ]);
    expect(result.code, 1);
    expect(result.errors, contains('Duplicate'));
  });

  test('build rejects an asset symlink pointing outside its package', () async {
    workspace.addModule(
      'weather',
      miniApp: {
        'app_id': 'forecast',
        'build_id': 'release.1',
        'assets': {'notice.txt': 'notice.txt'},
      },
    );
    Link(workspace.file('modules/weather/notice.txt').path)
        .createSync(workspace.file('host/interface.yaml').path);

    final result = await workspace.run([
      'build',
      '--host',
      'host',
      '--dry-run',
    ]);
    expect(result.code, 1);
    expect(result.errors, contains('outside its package'));
  });

  for (final invalid in [
    (
      label: 'unknown declaration fields',
      change: <String, Object?>{'entry_point': 'lib/module.dart'},
    ),
    (
      label: 'traversal paths',
      change: <String, Object?>{'entrypoint': '../weather/lib/module.dart'},
    ),
    (
      label: 'missing source files',
      change: <String, Object?>{'entrypoint': 'lib/missing.dart'},
    ),
  ]) {
    test('build rejects ${invalid.label}', () async {
      workspace.addModule('weather');
      final pubspec = jsonDecode(
        workspace.file('modules/weather/pubspec.yaml').readAsStringSync(),
      ) as Map<String, Object?>;
      ((pubspec['flutter_mini_app'] as Map)['module'] as Map).addAll(
        invalid.change,
      );
      workspace.write('modules/weather/pubspec.yaml', jsonEncode(pubspec));

      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--dry-run',
      ]);
      expect(result.code, 1);
      expect(
        Directory(p.join(workspace.root.path, 'build')).existsSync(),
        isFalse,
      );
    });
  }

  for (final arguments in [
    ['build', '--dry-run'],
    ['build', '--host', 'unregistered', '--dry-run'],
    ['build', '--host', 'host', '--mode', 'profile', '--dry-run'],
    ['build', '--host', 'host', '--output', 'host', '--dry-run'],
  ]) {
    test('build rejects invalid arguments: ${arguments.join(' ')}', () async {
      workspace.addModule('weather');
      final result = await workspace.run(arguments);
      expect(result.code, 1);
    });
  }
}

List<String> _packages(String inventory) =>
    ((jsonDecode(inventory) as Map)['modules'] as List)
        .map((module) => (module as Map)['package'] as String)
        .toList();

class _Workspace {
  _Workspace() : root = Directory.systemTemp.createTempSync('mini-app-cli-') {
    write(
      'host/pubspec.yaml',
      jsonEncode({
        'name': 'test_host',
        'flutter_mini_app': {
          'host': {
            'entrypoint': 'lib/main.dart',
            'interface': 'interface.yaml',
            'host_api_version': 2,
          },
        },
      }),
    );
    write('host/lib/main.dart', 'void main() {}');
    write('host/interface.yaml', 'callable:\n  - library: dart:core\n');
    _saveMembers();
  }

  final Directory root;
  final List<String> members = ['host'];

  File file(String path) => File(p.join(root.path, path));

  void write(String path, String contents) {
    final target = file(path);
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(contents);
  }

  void addModule(
    String name, {
    String version = '1.2.3',
    bool marked = true,
    Map<String, Object?>? miniApp,
  }) {
    final directory = 'modules/$name';
    write(
      '$directory/pubspec.yaml',
      jsonEncode({
        'name': name,
        'version': version,
        if (marked)
          'flutter_mini_app': {
            'module': {
              'entrypoint': 'lib/module.dart',
              if (miniApp != null) 'mini_app': miniApp,
            },
          },
      }),
    );
    write(
      '$directory/lib/module.dart',
      "@pragma('dyn-module:entry-point')\nObject? dynamicModuleEntrypoint() => '$name';\n",
    );
    members.add(directory);
    _saveMembers();
  }

  void setDevRepository(Object? configuration) {
    editPubspec('host', (pubspec) {
      (pubspec['flutter_mini_app'] as Map)['dev_repository'] = configuration;
    });
  }

  void editPubspec(String directory, void Function(Map<String, dynamic>) edit) {
    final pubspec = jsonDecode(
      file('$directory/pubspec.yaml').readAsStringSync(),
    ) as Map<String, dynamic>;
    edit(pubspec);
    write('$directory/pubspec.yaml', jsonEncode(pubspec));
  }

  void _saveMembers() => write(
    'pubspec.yaml',
    jsonEncode({'name': 'test_workspace', 'workspace': members}),
  );

  // Exercise the real compiler through the public command. No SDK source or
  // Engine cache is changed; this fixture only links the existing pinned inputs.
  Future<void> usePinnedToolchain() async {
    final library = await Isolate.resolvePackageUri(
      Uri.parse('package:mini_app_tool/mini_app_tool.dart'),
    );
    final repository = File.fromUri(library!).parent.parent.parent.parent;
    Link(p.join(root.path, 'flutter'))
        .createSync(p.join(repository.path, 'flutter'));
    File(p.join(repository.path, '.flutter-source-revision'))
        .copySync(p.join(root.path, '.flutter-source-revision'));
    writePackageConfig();
  }

  void writePackageConfig() => write(
    '.dart_tool/package_config.json',
    jsonEncode({
      'configVersion': 2,
      'packages': [
        for (final member in members)
          {
            'name': (jsonDecode(
              file('$member/pubspec.yaml').readAsStringSync(),
            ) as Map)['name'],
            'rootUri': Directory(p.join(root.path, member)).uri.toString(),
            'packageUri': 'lib/',
            'languageVersion': '3.14',
          },
      ],
    }),
  );

  Future<({int code, String output, String errors})> run(
    List<String> arguments, {
    Map<String, String> environment = const {},
  }) async {
    final output = StringBuffer();
    final errors = StringBuffer();
    final code = await runMiniAppTool(
      [...arguments, '--workspace', root.path],
      output: output,
      errors: errors,
      environment: environment,
    );
    return (code: code, output: output.toString(), errors: errors.toString());
  }
}
