# mini_app_protocol

This pure Dart package defines the signed archive and release documents shared
by the [build tool](../mini_app_tool/README.md), [development server](../mini_app_server/README.md)
and [SDK](../mini_app_sdk/README.md). It has no Flutter UI dependency.

| Format or type | Purpose |
| --- | --- |
| `.fma`, manifest schema 2 | Packages bytecode, assets and a signed manifest. The verifier checks the signature and payload integrity. |
| `miniAppHostApiVersion` | The host API version, currently `2`. The tool writes it into the manifest and includes it in the runtime fingerprint. The SDK checks it on load. Hosts omit this field from their pubspec. |
| `MiniAppPackageMetadata` | Identifies a version, build and runtime and gives the package URL, SHA-256 and size. |
| `MiniAppVersionCatalog`, schema 1 | Describes all available versions of one app for repository import. |
| `MiniAppReleaseMetadata`, schema 1 | Identifies the active package selected by the server for the SDK to fetch. |

The manifest schema, release document schemas and host API version evolve
independently. Building a catalog leaves every version unpublished. The server
requires an explicit selection and ignores catalog order, defaults and the
legacy `initialActiveVersion` field.
