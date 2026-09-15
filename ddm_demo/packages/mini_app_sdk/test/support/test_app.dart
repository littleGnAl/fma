import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mini_app_sdk/mini_app_sdk.dart';

class TestApp implements MiniApp {
  TestApp(this.scope, {this.onEvent});

  final MiniAppScope scope;
  final FutureOr<void> Function(MiniAppLifecycleEvent)? onEvent;

  @override
  MiniPageFactory pageFactory(String route, {Object? args}) {
    if (route != '/home' && route != '/detail' && route != '/') {
      throw const MiniAppException(
        code: MiniAppErrorCode.routeNotFound,
        message: 'Unknown page',
      );
    }
    return (pageContext) => Builder(
      builder: (context) => Scaffold(
        body: Column(
          children: [
            Text('${pageContext.scope.appId}:${scope.version}:$args'),
            if (route == '/home')
              TextButton(
                onPressed: () =>
                    MiniAppNavigator.of(context)
                        .push<String>('/detail', args: 'detail'),
                child: const Text('Open detail'),
              ),
            TextButton(
              onPressed: () => MiniAppNavigator.of(context).pop('done'),
              child: const Text('Return result'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  MiniPageSharedComponentFactory componentFactory(
    String route, {
    Object? args,
  }) {
    throw const MiniAppException(
      code: MiniAppErrorCode.componentNotFound,
      message: 'Unknown component',
    );
  }

  @override
  FutureOr<void> onLifecycle(MiniAppLifecycleEvent event) =>
      onEvent?.call(event);

  @override
  FutureOr<void> close() {}
}
