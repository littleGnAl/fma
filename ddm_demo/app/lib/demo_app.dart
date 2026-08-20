import 'package:flutter/material.dart';
import 'package:host_api/host_api.dart';

typedef ModuleLoader = Future<List<Object?>> Function();

class DdmDemoApp extends StatelessWidget {
  const DdmDemoApp({
    required this.moduleLoader,
    required this.loadButtonLabel,
    super.key,
  });

  final ModuleLoader moduleLoader;
  final String loadButtonLabel;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter DDM Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: ModulesPage(
        moduleLoader: moduleLoader,
        loadButtonLabel: loadButtonLabel,
      ),
    );
  }
}

class ModulesPage extends StatefulWidget {
  const ModulesPage({
    required this.moduleLoader,
    required this.loadButtonLabel,
    super.key,
  });

  final ModuleLoader moduleLoader;
  final String loadButtonLabel;

  @override
  State<ModulesPage> createState() => _ModulesPageState();
}

class _ModulesPageState extends State<ModulesPage> implements ModuleRegistry {
  final Map<String, String> _messages = <String, String>{};
  final List<Widget> _widgets = <Widget>[];
  String _status = 'Modules have not been loaded.';
  bool _isLoading = false;

  @override
  void registerMessage(String moduleId, String message) {
    _messages[moduleId] = message;
  }

  Future<void> _loadModules() async {
    setState(() {
      _isLoading = true;
      _messages.clear();
      _widgets.clear();
      _status = 'Loading modules…';
    });

    try {
      final results = await widget.moduleLoader();
      for (final result in results) {
        if (result is ModuleInitializer) {
          result(this);
        } else if (result is Widget) {
          _widgets.add(result);
        } else {
          throw StateError(
            'Module returned ${result.runtimeType}; '
            'expected ModuleInitializer or Widget.',
          );
        }
      }

      setState(() {
        _status =
            'Loaded ${_messages.length} logic modules and '
            '${_widgets.length} Flutter widget modules.';
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to load a module: $error\n$stackTrace');
      setState(() {
        _status = 'Load failed: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Flutter DDM Demo')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_status, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _isLoading ? null : _loadModules,
              icon: _isLoading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download),
              label: Text(widget.loadButtonLabel),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: ListView(
                children: [
                  for (final entry in _messages.entries)
                    Card(
                      child: ListTile(
                        title: Text(entry.key),
                        subtitle: Text(entry.value),
                      ),
                    ),
                  for (final loadedWidget in _widgets)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: loadedWidget,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
