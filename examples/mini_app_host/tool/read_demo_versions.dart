import 'dart:convert';
import 'dart:io';

// Only the example selects its Apps and the baseline/updated release fixtures.
// The compiler builds explicitly supplied modules without selecting a release.
void main(List<String> arguments) {
  final inventory = jsonDecode(
    File(arguments.single).readAsStringSync(),
  ) as Map<String, Object?>;
  final modules = (inventory['modules']! as List).cast<Map<String, Object?>>();
  final versions = [
    for (final package in const [
      'mini_app_example_a_v1',
      'mini_app_example_a_v2',
      'mini_app_example_b',
    ])
      modules.singleWhere((module) => module['package'] == package)['version']!
          as String,
  ];
  stdout.writeln(versions.join(' '));
}
