import 'dart:async';
import 'dart:convert';

import 'package:host_api/material_mini_app.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

MiniAppInitializer createHelloMiniAppInitializer(String versionLabel) {
  return (MiniAppRegistrar registrar) {
    registrar.registerPage(
      '/home',
      (context) => _HelloHome(context: context, versionLabel: versionLabel),
    );
    registrar.registerPage(
      '/detail',
      (context) => _HelloDetail(context: context, versionLabel: versionLabel),
    );
  };
}

final class _HelloHome extends StatefulWidget {
  const _HelloHome({required this.context, required this.versionLabel});

  final MiniPageContext context;
  final String versionLabel;

  @override
  State<_HelloHome> createState() => _HelloHomeState();
}

final class _HelloHomeState extends State<_HelloHome> {
  var _smokeNavigationScheduled = false;

  @override
  Widget build(BuildContext buildContext) {
    final assetMessage = utf8.decode(
      widget.context.assets.bytes('message.txt'),
    );
    if (widget.context.query['smokeRoute'] == 'true' &&
        !_smokeNavigationScheduled) {
      _smokeNavigationScheduled = true;
      Timer.run(() async {
        if (!mounted) {
          return;
        }
        await widget.context.navigator.push(
          '/detail',
          query: const <String, String>{
            'source': 'mounted-home-smoke',
            'smokePop': 'true',
          },
        );
      });
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('Hello Mini App ${widget.versionLabel}'),
          const SizedBox(height: 12),
          Text(assetMessage),
          const SizedBox(height: 12),
          Text('Session ${widget.context.sessionId}'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              widget.context.navigator.push(
                '/detail',
                query: <String, String>{
                  'source': 'home-${widget.versionLabel}',
                },
              );
            },
            child: Text('Open ${widget.versionLabel} detail'),
          ),
        ],
      ),
    );
  }
}

final class _HelloDetail extends StatefulWidget {
  const _HelloDetail({required this.context, required this.versionLabel});

  final MiniPageContext context;
  final String versionLabel;

  @override
  State<_HelloDetail> createState() => _HelloDetailState();
}

final class _HelloDetailState extends State<_HelloDetail> {
  var _smokePopScheduled = false;

  @override
  Widget build(BuildContext buildContext) {
    if (widget.context.query['smokePop'] == 'true' && !_smokePopScheduled) {
      _smokePopScheduled = true;
      Timer.run(() {
        if (mounted) {
          widget.context.navigator.pop();
        }
      });
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('Hello detail from ${widget.versionLabel}'),
          const SizedBox(height: 12),
          Text('Source: ${widget.context.query['source'] ?? 'direct'}'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: widget.context.navigator.pop,
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }
}
