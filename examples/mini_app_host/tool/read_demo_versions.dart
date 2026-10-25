import 'dart:convert';
import 'dart:io';

// Only the example knows which packages are its baseline and updated fixtures.
// The compiler builds every marked package without selecting a release.
void main(List<String> arguments) {
  final inventory = jsonDecode(
    File(arguments.single).readAsStringSync(),
  ) as Map<String, Object?>;
  final modules = (inventory['modules']! as List).cast<Map<String, Object?>>();
  final versions = [
    for (final package in const [
      'feature_mini_app_hello_v1',
      'feature_mini_app_hello_v2',
    ])
      modules.singleWhere((module) => module['package'] == package)['version']!
          as String,
  ];
  stdout.writeln(versions.join(' '));
}
