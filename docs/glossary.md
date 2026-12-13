# Flutter MiniApp glossary

A host can open multiple versions of a first-party mini-app over time.
These terms distinguish its identity from the objects created as it runs.

| Term | Meaning |
| --- | --- |
| Mini-app | An independently published application with a stable ID across versions and launches. |
| App | The business object created for one run. It owns shared application state, handles lifecycle events and supplies factories for pages and components. Use `App` for this object to distinguish it from a module. |
| Session | The host's management context for one run. It ties the App to a selected version, pages, components and resources. |
| Page | One instance of a page and its state. Several instances can share a route. |
| Shared component | UI that another app can embed in its own widget tree. Each mount has independent widget state and can render without a separate page. |
| Provider | The mini-app exporting a component. Its identity stays the same wherever the component is mounted. |
| Consumer | The app embedding another mini-app's component. |
| Module | A loadable unit of code. An app can consist of several modules or subpackages. Each unit can have a different lifetime from the App object. |
