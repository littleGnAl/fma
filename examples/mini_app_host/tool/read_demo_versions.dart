import 'dart:convert';
import 'dart:io';

// Only the example's smoke scenario knows that it compares two hello releases.
// Neither the compiler nor repository builder contains this fixture selection.
void main(List<String> arguments) {
  final inventory = jsonDecode(
    File(arguments.single).readAsStringSync(),
  ) as Map<String, Object?>;
  final modules = (inventory['modules']! as List).cast<Map<String, Object?>>();
  final hello = modules
      .where(
        (module) =>
            (module['miniApp'] as Map<String, Object?>?)?['appId'] == 'hello',
      )
      .toList();
  final initial = hello.singleWhere(
    (module) => (module['miniApp']! as Map<String, Object?>)['initial'] == true,
  );
  final updated = hello.singleWhere((module) => !identical(module, initial));
  stdout.writeln('${initial['version']} ${updated['version']}');
}
