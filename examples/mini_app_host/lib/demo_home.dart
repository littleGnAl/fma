import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

import 'demo_smoke.dart';

// The visible home page belongs to the downloaded example A. This host page
// only starts it and offers recovery if preparation fails or is cancelled.
class DemoHome extends StatefulWidget {
  const DemoHome({
    required this.autorunSmoke,
    required this.smokeRunId,
    super.key,
  });

  final bool autorunSmoke;
  final String smokeRunId;

  @override
  State<DemoHome> createState() => _DemoHomeState();
}

class _DemoHomeState extends State<DemoHome> {
  bool _opening = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open());
    });
  }

  Future<void> _open() async {
    setState(() {
      _opening = true;
      _message = null;
    });
    try {
      final navigator = MiniAppNavigator.of(context);
      if (widget.autorunSmoke) {
        await runDemoSmoke(navigator: navigator, runId: widget.smokeRunId);
        if (mounted) setState(() => _message = 'Validation complete');
      } else {
        await navigator.push<void>(
          '/home',
          appId: 'example_a',
          args: const {'isRoot': true},
        );
        if (mounted) {
          setState(() => _message = 'Example A is closed. You can reopen it.');
        }
      }
    } on Object catch (error, stack) {
      debugPrint('$error\n$stack');
      if (mounted) {
        setState(() => _message = 'Could not open Example A: $error');
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('MiniApp Example')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: _opening
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_message ?? 'Example A is unavailable'),
                  if (!widget.autorunSmoke) ...[
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _open, child: const Text('Reopen')),
                  ],
                ],
              ),
      ),
    ),
  );
}
