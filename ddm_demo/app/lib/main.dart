import 'package:dynamic_modules/dynamic_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:host_api/host_api.dart';

void main() {
  runApp(const DdmDemoApp());
}

class DdmDemoApp extends StatelessWidget {
  const DdmDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter DDM Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: const DynamicModulesPage(),
    );
  }
}

class DynamicModulesPage extends StatefulWidget {
  const DynamicModulesPage({super.key});

  @override
  State<DynamicModulesPage> createState() => _DynamicModulesPageState();
}

class _DynamicModulesPageState extends State<DynamicModulesPage>
    implements ModuleRegistry {
  static const _moduleAssets = <String>[
    'assets/ddm/feature_hello.bytecode',
    'assets/ddm/feature_math.bytecode',
    'assets/ddm/feature_widget.bytecode',
  ];

  final Map<String, String> _messages = <String, String>{};
  final List<Widget> _dynamicWidgets = <Widget>[];
  String _status = 'Bytecode modules have not been loaded.';
  bool _isLoading = false;

  @override
  void registerMessage(String moduleId, String message) {
    _messages[moduleId] = message;
  }

  Future<void> _loadModules() async {
    setState(() {
      _isLoading = true;
      _messages.clear();
      _dynamicWidgets.clear();
      _status = 'Loading bytecode assets…';
    });

    try {
      for (final asset in _moduleAssets) {
        final data = await rootBundle.load(asset);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final entryPointResult = await loadModuleFromBytes(bytes);
        if (entryPointResult is ModuleInitializer) {
          entryPointResult(this);
        } else if (entryPointResult is Widget) {
          _dynamicWidgets.add(entryPointResult);
        } else {
          throw StateError(
            '$asset returned ${entryPointResult.runtimeType}; '
            'expected ModuleInitializer or Widget.',
          );
        }
      }

      setState(() {
        _status =
            'Loaded ${_messages.length} logic modules and '
            '${_dynamicWidgets.length} Flutter widget modules.';
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to load a dynamic module: $error\n$stackTrace');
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
              label: const Text('Load bytecode modules'),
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
                  for (final widget in _dynamicWidgets)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: widget,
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
