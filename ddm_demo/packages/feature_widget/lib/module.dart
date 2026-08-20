import 'package:flutter/material.dart';

@pragma('dyn-module:entry-point')
Object? dynamicModuleEntrypoint() {
  return Card(
    color: Colors.deepPurple.shade50,
    child: const Padding(
      padding: EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.extension, color: Colors.deepPurple),
          SizedBox(height: 8),
          Text('This Material Card was defined in dynamic bytecode.'),
        ],
      ),
    ),
  );
}
