import 'dart:async';
import 'dart:convert';

import 'package:mini_app_material/mini_app_material.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'example_ui.dart';

MiniAppFactory createExampleBFactory() =>
    (scope) => _ExampleBApp(scope);

final class _ExampleBApp implements MiniApp {
  _ExampleBApp(this.scope);
  final MiniAppScope scope;

  @override
  MiniPageFactory pageFactory(String route, {Object? args}) {
    final parameters = exampleParameters(args);
    return switch (route) {
      '/home' => (context) => _ColorPicker(args: parameters),
      '/detail' => (context) => _ComponentDetail(
        scope: context.scope,
        args: parameters,
      ),
      _ => throw MiniAppException(
        code: MiniAppErrorCode.routeNotFound,
        message: 'Example B has no page at $route.',
      ),
    };
  }

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) {
    if (route != '/counter') {
      throw MiniAppException(
        code: MiniAppErrorCode.componentNotFound,
        message: 'Example B has no component at $route.',
      );
    }
    final parameters = exampleParameters(args);
    return (context) => _Counter(scope: context.scope, args: parameters);
  }

  @override
  void onLifecycle(MiniAppLifecycleEvent event) {}

  @override
  void close() {}
}

final _colors = exampleColors.keys.toList();

final class _ColorPicker extends StatefulWidget {
  const _ColorPicker({required this.args});
  final Map<String, Object?> args;

  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

final class _ColorPickerState extends State<_ColorPicker> {
  late String _selected =
      widget.args['selectedColor'] as String? ?? _colors.first;

  @override
  void initState() {
    super.initState();
    if (widget.args['smokePop'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _selected = 'Orange';
        _confirm();
      });
    }
  }

  void _confirm() => MiniAppNavigator.of(context).pop<String>(_selected);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Example B · Choose a color')),
    body: exampleBody([
      exampleHint('Separate mini-app · Example B'),
      const SizedBox(height: 18),
      const Text(
        'Choose a color',
        style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 9),
      exampleHint('Confirm to return to the home page.'),
      const SizedBox(height: 20),
      for (var index = 0; index < _colors.length; index++)
        Padding(
          padding: const EdgeInsets.only(bottom: 11),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: _selected == _colors[index]
                  ? const Color(0xfff3f6ff)
                  : Colors.white,
              side: BorderSide(
                color: _selected == _colors[index] ? exampleBlue : exampleLine,
              ),
              padding: const EdgeInsets.all(17),
            ),
            onPressed: () => setState(() => _selected = _colors[index]),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: exampleColors[_colors[index]],
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(_colors[index])),
                if (_selected == _colors[index])
                  const Icon(Icons.check, size: 20),
              ],
            ),
          ),
        ),
      const SizedBox(height: 9),
      FilledButton(
        onPressed: _confirm,
        child: Text('Choose $_selected and return'),
      ),
      TextButton(
        onPressed: () => MiniAppNavigator.of(context).pop(),
        child: const Text('Cancel selection'),
      ),
    ]),
  );
}

Map<String, Object?> _providerResult(MiniAppScope scope) => {
  'appId': scope.appId,
  'version': scope.version,
  'codeVersion': 'example_b-v1',
  'asset': utf8.decode(scope.assets.bytes('message.txt')),
};

final class _ComponentDetail extends StatefulWidget {
  const _ComponentDetail({required this.scope, required this.args});
  final MiniAppScope scope;
  final Map<String, Object?> args;

  @override
  State<_ComponentDetail> createState() => _ComponentDetailState();
}

final class _ComponentDetailState extends State<_ComponentDetail> {
  @override
  void initState() {
    super.initState();
    if (widget.args['smokePop'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close();
      });
    }
  }

  void _close() =>
      MiniAppNavigator.of(context)
          .pop<Map<String, Object?>>(_providerResult(widget.scope));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Example B · Component details')),
    body: exampleBody([
      exampleHint('Component provider · Example B'),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 38),
        decoration: BoxDecoration(
          color: const Color(0xffedf5ef),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This page belongs to Example B',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: exampleGreen,
              ),
            ),
            const SizedBox(height: 12),
            exampleHint(
              'Opened by the shared component on the home page. Return to continue using it.',
            ),
            const SizedBox(height: 16),
            exampleHint(
              utf8.decode(widget.scope.assets.bytes('message.txt')).trim(),
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      FilledButton(
        onPressed: _close,
        child: const Text('Return to the component'),
      ),
      const SizedBox(height: 16),
      exampleHint('This page and its assets belong to Example B.'),
    ]),
  );
}

final class _Counter extends StatefulWidget {
  const _Counter({required this.scope, required this.args});
  final MiniAppScope scope;
  final Map<String, Object?> args;

  @override
  State<_Counter> createState() => _CounterState();
}

final class _CounterState extends State<_Counter> {
  int _count = 0;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final callback = widget.args['onMounted'];
      if (callback
          is void Function(String, Future<Map<String, Object?>?> Function())) {
        callback(widget.scope.version, () => _openDetail(smoke: true));
      }
    });
  }

  Future<Map<String, Object?>?> _openDetail({bool smoke = false}) async {
    if (_opening) return null;
    setState(() => _opening = true);
    try {
      // The component's context resolves navigation in its provider, Example B.
      return await MiniAppNavigator.of(context).push<Map<String, Object?>>(
        '/detail',
        args: {if (smoke) 'smokePop': true},
      );
    } on Object catch (error) {
      if (smoke) rethrow;
      if (mounted) showExampleMessage(context, 'Unable to open: $error');
      return null;
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: const Color(0xfff1f7f4),
      border: Border.all(color: const Color(0xffdce9e2)),
      borderRadius: BorderRadius.circular(11),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  exampleHint('Example B counter'),
                  Text(
                    '$_count',
                    style: const TextStyle(fontSize: 30, color: exampleGreen),
                  ),
                ],
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: exampleGreen),
              onPressed: () => setState(() => _count++),
              child: const Text('+1'),
            ),
          ],
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: exampleGreen,
            padding: EdgeInsets.zero,
          ),
          onPressed: _opening ? null : () => _openDetail(),
          child: const Row(
            children: [
              Expanded(child: Text('Open Example B details')),
              SizedBox(width: 8),
              Icon(Icons.arrow_forward, size: 18),
            ],
          ),
        ),
      ],
    ),
  );
}
