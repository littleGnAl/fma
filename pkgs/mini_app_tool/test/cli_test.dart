import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mini_app_protocol/mini_app_protocol.dart';
import 'package:mini_app_tool/mini_app_tool.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late _Projects workspace;

  setUp(() => workspace = _Projects());
  tearDown(() => workspace.root.deleteSync(recursive: true));

  test('help advertises only package building', () async {
    final result = await workspace.run(['--help']);
    expect(result.code, 0);
    expect(result.output, contains('mini_app_tool build [options]'));
    expect(result.output, isNot(contains('serve')));
    expect(result.output, isNot(contains('list')));
    expect(result.output, isNot(contains('--repository')));
    expect(result.output, isNot(contains('--port')));
  });

  for (final command in ['list', 'serve']) {
    test('the removed $command command is rejected', () async {
      final result = await workspace.run([command]);
      expect(result.code, 1);
      expect(result.errors, contains('Unknown command: $command'));
      expect(
        Directory(p.join(workspace.root.path, 'host/build')).existsSync(),
        isFalse,
      );
    });
  }

  for (final option in ['repository', 'port']) {
    test('build rejects the removed --$option server option', () async {
      workspace.addModule('weather');
      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--$option',
        option == 'port' ? '8088' : 'repository',
        '--dry-run',
      ]);
      expect(result.code, 1);
      expect(
        result.errors,
        contains('Could not find an option named "--$option"'),
      );
    });
  }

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
      workspace.file('host/build/mini_apps/debug/build.json').existsSync(),
      isFalse,
    );
  });

  test(
    'dry-run describes only explicitly selected modules without a workspace',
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

      final all = await workspace.run(['build', '--host', 'host', '--dry-run']);
      expect(all.code, 0, reason: all.errors);
      expect(_packages(all.output), ['calculator', 'weather']);

      final selected = await workspace.run(
        ['build', '--host', 'host', '--dry-run'],
        modules: ['modules/weather'],
      );
      expect(selected.code, 0, reason: selected.errors);
      expect(_packages(selected.output), ['weather']);
      for (final module
          in (jsonDecode(selected.output) as Map)['modules'] as List) {
        expect((module as Map).containsKey('group'), isFalse);
      }
      expect(workspace.file('pubspec.yaml').existsSync(), isFalse);
      expect(
        workspace.file('host/.dart_tool/package_config.json').existsSync(),
        isFalse,
      );
      expect(
        workspace
            .file('modules/weather/.dart_tool/package_config.json')
            .existsSync(),
        isFalse,
      );
    },
  );

  test('an explicitly selected unmarked package is not a module', () async {
    workspace.addModule('shared', marked: false);
    final result = await workspace.run(
      ['build', '--host', 'host', '--dry-run'],
      modules: ['modules/shared'],
    );
    expect(result.code, 1);
    expect(result.errors, contains('module'));
  });

  test(
    'duplicate module paths are rejected before dependency preparation',
    () async {
      workspace.addModule('weather');
      final result = await workspace.run(
        ['build', '--host', 'host', '--dry-run'],
        modules: ['modules/weather', 'modules/weather'],
      );
      expect(result.code, 1);
      expect(result.errors, contains('Duplicate'));
      expect(
        workspace.file('host/.dart_tool/package_config.json').existsSync(),
        isFalse,
      );
    },
  );

  test('independent modules resolve private dependencies without adding them to the host', () async {
    workspace.addModule('weather');
    workspace.write(
      'modules/weather/private_models/pubspec.yaml',
      jsonEncode({
        'name': 'private_models',
        'environment': {'sdk': '>=3.14.0-143.0.dev <4.0.0'},
      }),
    );
    workspace.write(
      'modules/weather/private_models/lib/models.dart',
      "const forecast = 'Cloudy';",
    );
    workspace.editPubspec('modules/weather', (pubspec) {
      pubspec['dependencies'] = {
        'private_models': {'path': 'private_models'},
      };
    });
    workspace.write(
      'modules/weather/lib/module.dart',
      "import 'package:private_models/models.dart';\n@pragma('dyn-module:entry-point')\nObject? dynamicModuleEntrypoint() => forecast;\n",
    );
    await workspace.usePinnedToolchain();

    final result = await workspace.run(['build', '--host', 'host']);
    expect(result.code, 0, reason: result.errors);
    expect(
      workspace
          .file('host/build/mini_apps/debug/modules/weather.bytecode')
          .lengthSync(),
      greaterThan(0),
    );
    final hostConfig = jsonDecode(
      workspace.file('host/.dart_tool/package_config.json').readAsStringSync(),
    ) as Map;
    final moduleConfig = jsonDecode(
      workspace
          .file('modules/weather/.dart_tool/package_config.json')
          .readAsStringSync(),
    ) as Map;
    expect(
      (hostConfig['packages'] as List).any(
        (package) => package['name'] == 'private_models',
      ),
      isFalse,
    );
    expect(
      (moduleConfig['packages'] as List).any(
        (package) => package['name'] == 'private_models',
      ),
      isTrue,
    );
    expect(
      workspace.file('.dart_tool/package_config.json').existsSync(),
      isFalse,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'independent Flutter projects compile against the shared MiniApp SDK',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      final repository = await _repositoryRoot();
      for (final project in ['host', 'modules/weather']) {
        workspace.editPubspec(project, (pubspec) {
          pubspec['dependencies'] = {
            'mini_app_sdk': {
              'path': p.join(repository.path, 'pkgs/mini_app_sdk'),
            },
          };
          pubspec['dependency_overrides'] = {
            'mini_app_protocol': {
              'path': p.join(repository.path, 'pkgs/mini_app_protocol'),
            },
          };
        });
      }
      workspace.write(
        'host/lib/main.dart',
        "import 'package:mini_app_sdk/mini_app_sdk.dart';\nMiniAppScope? scope;\nvoid main() { print(scope?.appId); }\n",
      );
      workspace.write(
        'host/interface.yaml',
        "can-be-used-as-type:\n  - library: 'package:mini_app_sdk/mini_app_sdk.dart'\ncallable:\n  - library: 'dart:core'\n  - library: 'package:mini_app_sdk/mini_app_sdk.dart'\n",
      );
      workspace.write(
        'modules/weather/lib/module.dart',
        "import 'package:mini_app_sdk/mini_app_sdk.dart';\n@pragma('dyn-module:entry-point')\nObject? dynamicModuleEntrypoint() => (MiniAppScope scope) => scope.appId;\n",
      );

      final result = await workspace.run(['build', '--host', 'host']);

      expect(result.code, 0, reason: result.errors);
      expect(
        workspace
            .file('host/build/mini_apps/debug/modules/weather.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
      for (final project in ['host', 'modules/weather']) {
        final config = jsonDecode(
          workspace
              .file('$project/.dart_tool/package_config.json')
              .readAsStringSync(),
        ) as Map;
        expect(
          (config['packages'] as List).map((package) => package['name']),
          containsAll(['flutter', 'mini_app_sdk']),
        );
      }
      expect(workspace.file('pubspec.yaml').existsSync(), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('workspace members can reuse the package configuration generated by pub get', () async {
    workspace.addModule('weather');
    workspace.addModule('calendar');
    workspace.joinWorkspace();
    await workspace.usePinnedToolchain();

    final preview = await workspace.run([
      'build',
      '--host',
      'host',
      '--dry-run',
    ]);
    expect(preview.code, 0, reason: preview.errors);
    final plan = jsonDecode(preview.output) as Map;
    expect(plan['dependencyCommands'], hasLength(3));
    expect(plan.containsKey('commands'), isFalse);
    expect(
      workspace.file('.dart_tool/package_config.json').existsSync(),
      isFalse,
    );

    final result = await workspace.run(['build', '--host', 'host']);
    expect(result.code, 0, reason: result.errors);
    expect(
      workspace.file('.dart_tool/package_config.json').existsSync(),
      isTrue,
    );
    expect(
      workspace.file('host/.dart_tool/package_config.json').existsSync(),
      isFalse,
    );
    expect(
      workspace
          .file('modules/weather/.dart_tool/package_config.json')
          .existsSync(),
      isFalse,
    );
    for (final name in ['weather', 'calendar']) {
      expect(
        workspace
            .file('host/build/mini_apps/debug/modules/$name.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  for (final obsolete in [
    (
      directory: 'modules/weather',
      section: 'module',
      key: 'group',
      value: 'apps',
    ),
    (directory: 'host', section: 'host', key: 'groups', value: ['apps']),
    (directory: 'host', section: 'host', key: 'host_api_version', value: 2),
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
    'independent projects can use a pinned archive outside their roots',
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
            .file('host/build/mini_apps/debug/modules/weather.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a newly selected module is compiled when rebuilding a schema-1 output',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      final first = await workspace.run(['build', '--host', 'host']);
      expect(first.code, 0, reason: first.errors);
      expect(
        workspace
            .file('host/build/mini_apps/debug/modules/weather.bytecode')
            .lengthSync(),
        greaterThan(0),
      );
      final inventory = workspace.file('host/build/mini_apps/debug/build.json');
      final previous = jsonDecode(inventory.readAsStringSync()) as Map;
      previous['schemaVersion'] = 1;
      inventory.writeAsStringSync(jsonEncode(previous));

      workspace.addModule('calendar');
      final second = await workspace.run(['build', '--host', 'host']);
      expect(second.code, 0, reason: second.errors);
      expect(
        _packages(
          workspace
              .file('host/build/mini_apps/debug/build.json')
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
            .file('host/build/mini_apps/debug/modules/calendar.bytecode')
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
      Directory(p.join(workspace.root.path, 'host', 'build')).existsSync(),
      isFalse,
    );
  });

  test(
    'build inventories all package versions without selecting a release',
    () async {
      final app = {'app_id': 'forecast', 'build_id': 'release.7'};
      workspace.addModule('weather_old', version: '1.2.0', miniApp: app);
      workspace.addModule('weather_new', version: '1.10.0', miniApp: app);
      final plan = await workspace.run([
        'build',
        '--host',
        'host',
        '--dry-run',
      ]);
      expect(plan.code, 0, reason: plan.errors);
      final inventory = jsonDecode(plan.output) as Map;
      expect(inventory.containsKey('devRepository'), isFalse);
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
              'host/build/mini_apps/debug/repository/releases/forecast.versions.json',
            )
            .readAsStringSync(),
      ) as Map;
      expect(catalog.containsKey('initialActiveVersion'), isFalse);
      expect(catalog.containsKey('active'), isFalse);
      expect(
        (catalog['releases'] as Map).keys,
        containsAll(['1.2.0', '1.10.0']),
      );
      final builtInventory = jsonDecode(
        workspace
            .file('host/build/mini_apps/debug/build.json')
            .readAsStringSync(),
      ) as Map;
      expect(builtInventory.containsKey('devRepository'), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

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

          final result = await workspace.run([
            'build',
            '--host',
            'host',
            '--dry-run',
          ]);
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
    'module initial flag rejects publication state in build configuration',
    () async {
      workspace.addModule(
        'weather',
        miniApp: {
          'app_id': 'forecast',
          'build_id': 'release.1',
          'initial': true,
        },
      );
      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--dry-run',
      ]);
      expect(result.code, 1);
      expect(result.errors, contains('Unknown configuration keys: {initial}'));
    },
  );

  test(
    'build rejects the removed development repository configuration',
    () async {
      workspace.addModule('weather');
      workspace.editPubspec('host', (pubspec) {
        (pubspec['flutter_mini_app'] as Map)['dev_repository'] = {
          'initial_versions': {'forecast': '1.2.3'},
        };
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
        contains('Unknown configuration keys: {dev_repository}'),
      );
    },
  );

  for (final configuration in [
    null,
    'enabled',
    {'modul': {}},
  ]) {
    test(
      'build rejects malformed flutter_mini_app namespace: $configuration',
      () async {
        workspace.addModule('weather');
        workspace.editPubspec('modules/weather', (pubspec) {
          pubspec['flutter_mini_app'] = configuration;
        });
        final result = await workspace.run([
          'build',
          '--host',
          'host',
          '--dry-run',
        ]);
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
      final output = 'host/build/mini_apps/debug';
      final catalogFile = workspace.file(
        '$output/repository/releases/forecast.versions.json',
      );
      final catalog = MiniAppVersionCatalog.fromJson(
        jsonDecode(catalogFile.readAsStringSync()),
      );
      final release = catalog.releases['1.2.3']!;
      expect(release.packageUrl, endsWith('.fma'));
      final bytes = File.fromUri(catalogFile.uri.resolve(release.packageUrl))
          .readAsBytesSync();
      final verified = MiniAppPackageVerifier(
        verifier: DevHmacManifestSigner(utf8.encode('test-only-signing-key')),
        expectedRuntimeId: workspace
            .file('$output/runtime_id')
            .readAsStringSync()
            .trim(),
      ).verify(bytes, expectedPackageSha256: release.packageSha256);
      expect(verified.manifest.appId, 'forecast');
      expect(verified.manifest.version, '1.2.3');
      expect(verified.manifest.buildId, 'release.7');
      expect(verified.manifest.hostApiVersion, miniAppHostApiVersion);
      final descriptor = workspace
          .file('$output/runtime_compatibility.txt')
          .readAsStringSync();
      expect(descriptor, contains('hostApiVersion=$miniAppHostApiVersion\n'));
      expect(
        workspace.file('$output/runtime_id').readAsStringSync().trim(),
        'sha256:${sha256Hex(utf8.encode(descriptor))}',
      );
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
    final inventory = workspace.file('host/build/mini_apps/debug/build.json');
    final original = inventory.readAsStringSync();

    workspace.addModule('broken');
    workspace.write(
      'modules/broken/lib/module.dart',
      'This is not valid Dart.',
    );
    final failed = await workspace.run(['build', '--host', 'host']);
    expect(failed.code, 1);
    expect(failed.errors, contains('broken'));
    expect(inventory.readAsStringSync(), original);
    expect(
      workspace
          .file('host/build/mini_apps/debug/modules/broken.bytecode')
          .existsSync(),
      isFalse,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'a failed pub get preserves the last build without invoking compilers',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      final first = await workspace.run(['build', '--host', 'host']);
      expect(first.code, 0, reason: first.errors);
      final inventory = workspace.file('host/build/mini_apps/debug/build.json');
      final original = inventory.readAsStringSync();
      workspace.editPubspec('modules/weather', (pubspec) {
        pubspec['dependencies'] = {
          'missing_models': {'path': 'missing_models'},
        };
      });
      final invoked = <List<String>>[];
      final failed = await workspace.run(
        ['build', '--host', 'host'],
        runCommand: (executable, arguments) {
          invoked.add([executable, ...arguments]);
          return Process.run(
            executable,
            arguments,
            environment: {
              'FLUTTER_ROOT': p.join(workspace.root.path, 'flutter'),
            },
          );
        },
      );

      expect(failed.code, 1);
      expect(failed.errors, contains('missing_models'));
      expect(
        invoked.any(
          (command) => command.any(
            (argument) =>
                argument.endsWith('gen_kernel_aot.dart.snapshot') ||
                argument.endsWith('dart2bytecode.dart.snapshot'),
          ),
        ),
        isFalse,
      );
      expect(inventory.readAsStringSync(), original);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'dry-run rejects a linked ownership marker without writing files',
    () async {
      workspace.addModule('weather');
      workspace.write('host/build/custom/keep.txt', 'user-owned');
      workspace.write(
        'marker.json',
        jsonEncode({'schemaVersion': 2, 'generator': 'mini_app_tool'}),
      );
      Link(workspace.file('host/build/custom/build.json').path)
          .createSync(workspace.file('marker.json').path);

      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--output',
        'build/custom',
        '--dry-run',
      ]);

      expect(result.code, 1);
      expect(result.errors, contains('build.json'));
      expect(
        workspace.file('host/build/custom/keep.txt').readAsStringSync(),
        'user-owned',
      );
      expect(
        workspace.file('host/.dart_tool/package_config.json').existsSync(),
        isFalse,
      );
    },
  );

  test('build refuses to replace a directory not owned by the tool', () async {
    workspace.addModule('weather');
    await workspace.usePinnedToolchain();
    workspace.write('host/build/custom/keep.txt', 'user-owned');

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
      workspace.file('host/build/custom/keep.txt').readAsStringSync(),
      'user-owned',
    );
  });

  test(
    'build cannot escape the build directory through a parent symlink',
    () async {
      workspace.addModule('weather');
      await workspace.usePinnedToolchain();
      Directory(p.join(workspace.root.path, 'host', 'build')).createSync();
      Link(p.join(workspace.root.path, 'host', 'build', 'redirect'))
          .createSync(p.join(workspace.root.path, 'modules', 'weather'));

      final result = await workspace.run([
        'build',
        '--host',
        'host',
        '--output',
        'build/redirect/generated',
      ]);

      expect(result.code, 1);
      expect(
        workspace.file('modules/weather/generated/build.json').existsSync(),
        isFalse,
      );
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
        Directory(p.join(workspace.root.path, 'host', 'build')).existsSync(),
        isFalse,
      );
    });
  }

  for (final arguments in [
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

  for (final arguments in [
    ['build', '--dry-run'],
    ['build', '--host', 'host', '--dry-run'],
  ]) {
    test('explicit inputs are required: ${arguments.join(' ')}', () async {
      workspace.addModule('weather');
      final result = await workspace.run(arguments, modules: []);
      expect(result.code, 1);
      expect(
        workspace.file('host/.dart_tool/package_config.json').existsSync(),
        isFalse,
      );
    });
  }

  test(
    'build requires a host even when a module was explicitly supplied',
    () async {
      workspace.addModule('weather');
      final result = await workspace.run(['build', '--dry-run']);
      expect(result.code, 1);
      expect(result.errors, contains('--host'));
    },
  );

  test('workspace is no longer a build input option', () async {
    workspace.addModule('weather');
    final result = await workspace.run([
      'build',
      '--workspace',
      workspace.root.path,
    ]);
    expect(result.code, 1);
    expect(result.errors, contains('--workspace'));
  });
}

List<String> _packages(String inventory) =>
    ((jsonDecode(inventory) as Map)['modules'] as List)
        .map((module) => (module as Map)['package'] as String)
        .toList();

Future<Directory> _repositoryRoot() async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:mini_app_tool/mini_app_tool.dart'),
  );
  return File.fromUri(library!).parent.parent.parent.parent;
}

class _Projects {
  _Projects() : root = Directory.systemTemp.createTempSync('mini-app-cli,') {
    write(
      'host/pubspec.yaml',
      jsonEncode({
        'name': 'test_host',
        'publish_to': 'none',
        'environment': {'sdk': '>=3.14.0-143.0.dev <4.0.0'},
        'flutter_mini_app': {
          'host': {
            'entrypoint': 'lib/main.dart',
            'interface': 'interface.yaml',
          },
        },
      }),
    );
    write('host/lib/main.dart', 'void main() {}');
    write('host/interface.yaml', 'callable:\n  - library: dart:core\n');
  }

  final Directory root;
  final List<String> selectedModules = [];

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
        'publish_to': 'none',
        'environment': {'sdk': '>=3.14.0-143.0.dev <4.0.0'},
        if (marked)
          'flutter_mini_app': {
            'module': {'entrypoint': 'lib/module.dart', 'mini_app': ?miniApp},
          },
      }),
    );
    write(
      '$directory/lib/module.dart',
      "@pragma('dyn-module:entry-point')\nObject? dynamicModuleEntrypoint() => '$name';\n",
    );
    if (marked) selectedModules.add(directory);
  }

  void editPubspec(String directory, void Function(Map<String, dynamic>) edit) {
    final pubspec = jsonDecode(
      file('$directory/pubspec.yaml').readAsStringSync(),
    ) as Map<String, dynamic>;
    edit(pubspec);
    write('$directory/pubspec.yaml', jsonEncode(pubspec));
  }

  void joinWorkspace() {
    final members = ['host', ...selectedModules];
    write(
      'pubspec.yaml',
      jsonEncode({
        'name': 'test_workspace',
        'publish_to': 'none',
        'environment': {'sdk': '>=3.14.0-143.0.dev <4.0.0'},
        'workspace': members,
      }),
    );
    for (final member in members) {
      editPubspec(member, (pubspec) => pubspec['resolution'] = 'workspace');
    }
  }

  // Exercise the real compiler through the public command. No SDK source or
  // Engine cache is changed; this fixture only links the existing pinned inputs.
  Future<void> usePinnedToolchain() async {
    final repository = await _repositoryRoot();
    final flutterRoot =
        Platform.environment['FLUTTER_ROOT'] ??
        p.join(repository.path, 'flutter');
    Link(p.join(root.path, 'flutter')).createSync(p.absolute(flutterRoot));
    File(p.join(repository.path, '.flutter-source-revision'))
        .copySync(p.join(root.path, '.flutter-source-revision'));
  }

  Future<({int code, String output, String errors})> run(
    List<String> arguments, {
    Map<String, String> environment = const {},
    List<String>? modules,
    CommandRunner? runCommand,
  }) async {
    final output = StringBuffer();
    final errors = StringBuffer();
    final explicit = [...arguments];
    final host = explicit.indexOf('--host');
    if (host >= 0 &&
        host + 1 < explicit.length &&
        !p.isAbsolute(explicit[host + 1])) {
      explicit[host + 1] = p.join(root.path, explicit[host + 1]);
    }
    for (final module in modules ?? selectedModules) {
      explicit.addAll(['--module', p.join(root.path, module)]);
    }
    if (!explicit.contains('--flutter-root')) {
      explicit.addAll(['--flutter-root', p.join(root.path, 'flutter')]);
    }
    final code = await runMiniAppTool(
      explicit,
      output: output,
      errors: errors,
      environment: environment,
      runCommand: runCommand,
    );
    return (code: code, output: output.toString(), errors: errors.toString());
  }
}
