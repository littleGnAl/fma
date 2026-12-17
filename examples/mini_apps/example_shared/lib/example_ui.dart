import 'package:mini_app_material/mini_app_material.dart';

const exampleInk = Color(0xff202b3d);
const exampleMuted = Color(0xff7a8596);
const exampleBlue = Color(0xff365fd9);
const exampleGreen = Color(0xff277766);
const exampleLine = Color(0xffe5e9ef);
const exampleColors = {
  'Blue': Color(0xff4468ce),
  'Green': Color(0xff338577),
  'Orange': Color(0xffc1874a),
};

Map<String, Object?> exampleParameters(Object? args) =>
    args == null ? const {} : args as Map<String, Object?>;

Widget exampleBody(List<Widget> children) => SafeArea(
  top: false,
  child: SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);

Widget exampleCard(List<Widget> children) => Container(
  margin: const EdgeInsets.only(bottom: 14),
  padding: const EdgeInsets.all(18),
  decoration: BoxDecoration(
    color: Colors.white,
    border: Border.all(color: exampleLine),
    borderRadius: BorderRadius.circular(15),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);

Widget exampleTitle(String title) => Text(
  title,
  style: const TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: exampleInk,
  ),
);

Widget exampleHint(String text) => Text(
  text,
  style: const TextStyle(fontSize: 12, color: exampleMuted, height: 1.8),
);

Widget exampleResult(String text, {bool success = false}) => Container(
  margin: const EdgeInsets.only(top: 12),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: success ? const Color(0xffedf6ef) : const Color(0xfff3f5f8),
    borderRadius: BorderRadius.circular(9),
  ),
  child: Text(
    text,
    style: TextStyle(
      fontSize: 13,
      color: success ? exampleGreen : exampleMuted,
    ),
  ),
);

void showExampleMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
