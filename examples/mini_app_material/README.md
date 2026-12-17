# MiniApp Material exports

The host and both example apps share this package as a Dart path dependency.
The `show` clauses in `lib/mini_app_material.dart` expose the Flutter types
used by their pages and components. The host's `dynamic_interface_mini_app.yaml`
references the same library URI.

```dart
import 'package:mini_app_material/mini_app_material.dart';
```

Keep the exports limited to the UI types the example needs.
The [SDK](../../pkgs/mini_app_sdk/README.md) defines the App, page,
component and navigation contracts. After changing the exports or the
library URI, rebuild the host and modules together so they use the same
`runtimeId`. See the [example host](../mini_app_host/README.md) for instructions.
