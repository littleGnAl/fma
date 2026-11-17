import 'package:flutter/material.dart';
import 'package:mini_app_sdk/mini_app_host.dart';

class DemoSplash extends StatelessWidget {
  const DemoSplash({required this.splash, super.key});
  final MiniAppSplashContext splash;

  @override
  Widget build(BuildContext context) {
    final isExampleB = splash.appId == 'example_b';
    final color = isExampleB
        ? const Color(0xff087f8c)
        : const Color(0xff4f46e5);
    final title = isExampleB ? 'Example B' : 'Example A';
    final stage = switch (splash.stage) {
      MiniAppPreparationStage.resolving => 'Finding an available version',
      MiniAppPreparationStage.downloading => 'Downloading the mini app',
      MiniAppPreparationStage.verifying => 'Verifying code and resources',
      MiniAppPreparationStage.installing => 'Caching the mini app',
      MiniAppPreparationStage.loading => 'Loading app code',
      MiniAppPreparationStage.creating => 'Starting the app',
      MiniAppPreparationStage.resolvingPage => 'Opening the page',
      MiniAppPreparationStage.awaitingRetry => 'Unable to prepare the app',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Opening mini app')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 40,
                backgroundColor: color.withValues(alpha: .1),
                child: Icon(
                  isExampleB ? Icons.explore_outlined : Icons.science_outlined,
                  color: color,
                  size: 40,
                ),
              ),
              const SizedBox(height: 24),
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              Text(stage, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              if (splash.error == null)
                LinearProgressIndicator(color: color)
              else ...[
                const Text(
                  'Check the server connection and try again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                if (splash.retry != null)
                  FilledButton(
                    onPressed: splash.retry,
                    child: const Text('Retry'),
                  ),
              ],
              const SizedBox(height: 16),
              TextButton(onPressed: splash.cancel, child: const Text('Cancel')),
            ],
          ),
        ),
      ),
    );
  }
}
