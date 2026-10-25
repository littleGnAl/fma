import 'dart:convert';
import 'dart:io';

// Only the example's smoke scenario knows that it compares two hello releases.
// Neither the compiler nor repository builder contains this fixture selection.
void main(List<String> arguments) {
  final catalog = jsonDecode(
    File(arguments.single).readAsStringSync(),
  ) as Map<String, Object?>;
  final initial = catalog['initialActiveVersion']! as String;
  final releases = catalog['releases']! as Map<String, Object?>;
  if (catalog['appId'] != 'hello' ||
      releases.length != 2 ||
      !releases.containsKey(initial)) {
    throw const FormatException(
      'Expected two hello releases and a valid initial version.',
    );
  }
  final updated = releases.keys.singleWhere((version) => version != initial);
  stdout.writeln('$initial $updated');
}
