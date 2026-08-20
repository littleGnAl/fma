import 'package:flutter/material.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return const Column(
    mainAxisSize: MainAxisSize.min,
    children: [DynamicStatelessCard(), DynamicCounterCard()],
  );
}

/// This StatelessWidget class and its build method exist only in bytecode.
class DynamicStatelessCard extends StatelessWidget {
  const DynamicStatelessCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.amber.shade50,
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.widgets, color: Colors.orange),
            SizedBox(width: 12),
            Expanded(
              child: Text('StatelessWidget defined in dynamic bytecode.'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Both this StatefulWidget and its State exist only in dynamic bytecode.
class DynamicCounterCard extends StatefulWidget {
  const DynamicCounterCard({super.key});

  @override
  State<DynamicCounterCard> createState() => _DynamicCounterCardState();
}

class _DynamicCounterCardState extends State<DynamicCounterCard> {
  int _count = 0;

  void _increment() {
    setState(() {
      _count += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.deepPurple.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.extension, color: Colors.deepPurple),
            const SizedBox(height: 8),
            Text('Dynamic bytecode counter: $_count'),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _increment,
              child: const Text('Increment dynamic counter'),
            ),
          ],
        ),
      ),
    );
  }
}
