# Flutter MiniApp glossary

A host can open multiple versions of a first-party mini-app over time.
These terms distinguish its identity from the objects created as it runs.

| Term | Meaning |
| --- | --- |
| Mini-app | An independently published application with a stable ID across versions and launches. |
| Release | A specific build of a mini-app for a host runtime, with the package URL, hash and size required to download and verify it. |
| Runtime ID | A fingerprint of the host build and toolchain. The host and the signed package must agree on this value. |
| Module | A unit of Dart bytecode. The SDK loads exactly one module named `main` from each `.fma` package. |
| App | The `MiniApp` object created for one session. It owns shared state, handles lifecycle events and supplies factories for pages and components. |
| Session | The host's management context for one run. It ties the App to a selected version, pages, components and resources. |
| Page | One instance of a page and its state. Several instances can share a route. |
| Shared component | UI that another app can embed in its own widget tree. Each mount has independent widget state and can render without a separate page. |
| Provider | The mini-app exporting a component. Its identity stays the same wherever the component is mounted. |
| Consumer | The app embedding another mini-app's component. |
