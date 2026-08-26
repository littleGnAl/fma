import 'dart:convert';

import 'package:host_api/material_no_icons.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return (MiniAppRegistrar registrar) {
    registrar.registerPage('/home', _buildHome);
    registrar.registerPage('/detail', _buildDetail);
  };
}

Object _buildHome(MiniPageContext context) => _HelloHome(context: context);

Object _buildDetail(MiniPageContext context) => _HelloDetail(context: context);

final class _HelloHome extends StatelessWidget {
  const _HelloHome({required this.context});

  final MiniPageContext context;

  @override
  Widget build(BuildContext buildContext) {
    final assetMessage = utf8.decode(context.assets.bytes('message.txt'));
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('Hello Mini App v1'),
          const SizedBox(height: 12),
          Text(assetMessage),
          const SizedBox(height: 12),
          Text('Session ${context.sessionId}'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              context.navigator.push(
                '/detail',
                query: const <String, String>{'source': 'home-v1'},
              );
            },
            child: const Text('Open v1 detail'),
          ),
        ],
      ),
    );
  }
}

final class _HelloDetail extends StatelessWidget {
  const _HelloDetail({required this.context});

  final MiniPageContext context;

  @override
  Widget build(BuildContext buildContext) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('Hello detail from v1'),
          const SizedBox(height: 12),
          Text('Source: ${context.query['source'] ?? 'direct'}'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: context.navigator.pop,
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }
}
