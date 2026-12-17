import 'dart:async';
import 'dart:convert';

import 'package:mini_app_material/mini_app_material.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'example_ui.dart';

MiniAppFactory createExampleAFactory(String versionLabel) =>
    (scope) => _ExampleAApp(scope, versionLabel);

final class _ExampleAApp implements MiniApp {
  _ExampleAApp(this.scope, this.versionLabel);
  final MiniAppScope scope;
  final String versionLabel;

  @override
  MiniPageFactory pageFactory(String route, {Object? args}) {
    final parameters = exampleParameters(args);
    return switch (route) {
      '/home' => (context) => _ExampleAHome(app: this, args: parameters),
      '/detail' => (context) => _ExampleADetail(app: this, args: parameters),
      _ => throw MiniAppException(
        code: MiniAppErrorCode.routeNotFound,
        message: 'Example A has no page at $route.',
      ),
    };
  }

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) => throw MiniAppException(
    code: MiniAppErrorCode.componentNotFound,
    message: 'Example A has no component at $route.',
  );

  @override
  void onLifecycle(MiniAppLifecycleEvent event) {}

  @override
  void close() {}
}

final class _ExampleAHome extends StatefulWidget {
  const _ExampleAHome({required this.app, required this.args});
  final _ExampleAApp app;
  final Map<String, Object?> args;

  @override
  State<_ExampleAHome> createState() => _ExampleAHomeState();
}

final class _ExampleAHomeState extends State<_ExampleAHome> {
  String? _detailResult;
  String? _color;
  bool _busy = false;
  final _componentReady = Completer<void>();
  String? _componentVersion;
  Future<Map<String, Object?>?> Function()? _openComponentDetail;

  bool get _smoke => widget.args['smokeRoute'] == true;

  @override
  void initState() {
    super.initState();
    if (_smoke) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runSmoke());
    }
  }

  Future<void> _runSmoke() async {
    final navigator = MiniAppNavigator.of(context);
    try {
      final trips = widget.args['detailTrips'] as int? ?? 1;
      for (var index = 0; index < trips; index++) {
        await _openDetail();
      }
      await _openExampleB();
      await _componentReady.future.timeout(const Duration(seconds: 15));
      final componentDetail = await _openComponentDetail!();
      if (mounted) {
        navigator.pop<Map<String, Object?>>({
          'version': widget.app.scope.version,
          'codeVersion': widget.app.versionLabel,
          'asset': utf8.decode(widget.app.scope.assets.bytes('message.txt')),
          'detailResult': _detailResult,
          'crossAppColor': _color,
          'componentVersion': _componentVersion,
          'componentDetail': componentDetail,
          'trips': trips,
        });
      }
    } on Object catch (error) {
      if (mounted) navigator.pop<Map<String, Object?>>({'error': '$error'});
    }
  }

  Future<void> _openDetail() => _navigate(() async {
    final result = await MiniAppNavigator.of(context).push<String>(
      '/detail',
      args: {
        'message': _detailResult ?? 'Hello, MiniApp.',
        if (_smoke) 'smokePop': true,
      },
    );
    if (!mounted) return;
    if (result != null) {
      setState(() => _detailResult = result);
    } else {
      showExampleMessage(
        context,
        _detailResult == null
            ? 'Editing cancelled. No message returned.'
            : 'Editing cancelled. Previous message kept.',
      );
    }
  });

  Future<void> _openExampleB() => _navigate(() async {
    final result = await MiniAppNavigator.of(context).push<String>(
      '/home',
      appId: 'example_b',
      args: {'selectedColor': _color, if (_smoke) 'smokePop': true},
    );
    if (!mounted) return;
    if (result != null) {
      setState(() => _color = result);
    } else {
      showExampleMessage(
        context,
        _color == null
            ? 'Selection cancelled.'
            : 'Selection cancelled. Previous color kept.',
      );
    }
  });

  Future<void> _navigate(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (error) {
      if (_smoke) rethrow;
      if (mounted) showExampleMessage(context, 'Unable to open: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onComponentMounted(
    String version,
    Future<Map<String, Object?>?> Function() openDetail,
  ) {
    _componentVersion = version;
    _openComponentDetail = openDetail;
    if (!_componentReady.isCompleted) _componentReady.complete();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.args['isRoot'] != true,
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('MiniApp Example'),
      ),
      body: exampleBody([
        exampleCard([
          Row(
            children: [
              Expanded(child: exampleTitle('Basic flow')),
              exampleHint('Home → Details → Back'),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy ? null : _openDetail,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Open details'),
                SizedBox(width: 8),
                Icon(Icons.arrow_forward, size: 18),
              ],
            ),
          ),
          exampleResult(
            _detailResult == null
                ? 'The details result will appear here.'
                : 'Details returned: $_detailResult',
            success: _detailResult != null,
          ),
        ]),
        exampleCard([
          exampleTitle('Cross-app navigation'),
          const SizedBox(height: 5),
          exampleHint('Choose a color in Example B, then return here.'),
          const SizedBox(height: 13),
          OutlinedButton(
            onPressed: _busy ? null : _openExampleB,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(child: Text('Choose a color in Example B')),
                SizedBox(width: 8),
                Icon(Icons.open_in_new, size: 18),
              ],
            ),
          ),
          if (_color != null)
            Padding(
              padding: const EdgeInsets.only(top: 11),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: exampleColors[_color],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(child: Text('Received from Example B: $_color')),
                ],
              ),
            ),
        ]),
        exampleCard([
          exampleTitle('Shared component'),
          const SizedBox(height: 5),
          exampleHint('Provided by Example B.'),
          const SizedBox(height: 13),
          MiniAppComponent(
            appId: 'example_b',
            route: '/counter',
            args: {if (_smoke) 'onMounted': _onComponentMounted},
            loadingBuilder: (_) =>
                exampleHint('Preparing the Example B component…'),
            errorBuilder: (context, error, retry) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                exampleHint(
                  'Unable to load the Example B component: ${error.message}',
                ),
                if (retry != null)
                  TextButton(onPressed: retry, child: const Text('Retry')),
              ],
            ),
          ),
        ]),
      ]),
    ),
  );
}

final class _ExampleADetail extends StatefulWidget {
  const _ExampleADetail({required this.app, required this.args});
  final _ExampleAApp app;
  final Map<String, Object?> args;

  @override
  State<_ExampleADetail> createState() => _ExampleADetailState();
}

final class _ExampleADetailState extends State<_ExampleADetail> {
  late final _text = TextEditingController(
    text: widget.args['message'] as String? ?? 'Hello, MiniApp.',
  );

  @override
  void initState() {
    super.initState();
    if (widget.args['smokePop'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _confirm();
      });
    }
  }

  void _confirm() {
    final value = _text.text.trim();
    if (value.isEmpty) {
      showExampleMessage(context, 'Enter some text to return.');
      return;
    }
    MiniAppNavigator.of(context).pop<String>(value);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Details')),
    body: exampleBody([
      exampleHint('A page in Example A'),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: const Color(0xffedf2fd),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            exampleHint('Content from the mini-app package'),
            const SizedBox(height: 8),
            Text(
              utf8.decode(widget.app.scope.assets.bytes('message.txt')).trim(),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      const Text(
        'Edit a message',
        style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 9),
      exampleHint('Confirm to send the message back to the home page.'),
      const SizedBox(height: 20),
      TextField(
        controller: _text,
        minLines: 4,
        maxLines: 6,
        maxLength: 80,
        decoration: const InputDecoration(
          labelText: 'Message',
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _confirm,
        child: const Text('Confirm and return'),
      ),
      TextButton(
        onPressed: () => MiniAppNavigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ]),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}
