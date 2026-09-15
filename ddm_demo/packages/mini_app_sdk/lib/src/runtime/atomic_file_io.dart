import 'dart:io';
import 'dart:math';

final _atomicFileRandom = Random.secure();

Future<void> writeBytesAtomically(File destination, List<int> bytes) async {
  await destination.parent.create(recursive: true);
  final temporary = File(
    '${destination.path}.part-$pid-${DateTime.now().microsecondsSinceEpoch}-'
    '${_atomicFileRandom.nextInt(1 << 32)}',
  );
  try {
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(destination.path);
  } finally {
    if (await temporary.exists()) {
      await temporary.delete();
    }
  }
}
