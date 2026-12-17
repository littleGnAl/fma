# mini_app_protocol

This pure Dart package defines the signed archive and release documents shared
by the [build tool](../mini_app_tool/README.md), [development server](../mini_app_server/README.md)
and [SDK](../mini_app_sdk/README.md). It has no Flutter UI dependency.

| Format or type | Purpose |
| --- | --- |
| `.fma`, manifest schema 2 | Packages bytecode, assets and a signed manifest. The verifier checks the signature and payload integrity. |
| `miniAppHostApiVersion` | The tool includes host API version `2` in the manifest and runtime fingerprint. The SDK checks it on load. |
| `MiniAppPackageMetadata` | Identifies a version, build and runtime and gives the package URL, SHA-256 and size. |
| `MiniAppVersionCatalog`, schema 1 | Describes all available versions of one app for repository import. |
| `MiniAppReleaseMetadata`, schema 1 | Identifies the active package selected by the server for the SDK to fetch. |

## Archive layout

The build tool writes a ZIP archive with these entries.

| Entry | Contents |
| --- | --- |
| `manifest.json` | Canonical UTF-8 JSON with the app ID, version, build ID, runtime ID, host API version and payload declarations. |
| `manifest.sig` | Signature over the exact bytes of `manifest.json`. |
| `modules/main.bytecode` | The single `main` module required by the SDK. |
| `assets/<logical-name>` | One entry per declared asset. Assets are optional. |

The [verifier](lib/src/package.dart) checks the archive SHA-256 against the
release metadata. It authenticates the manifest and checks each payload's
size and SHA-256 against the signed declarations. Missing or undeclared
files fail verification.

Archives may contain up to 1,024 entries and expand to at most 128 MiB.
Each payload is limited to 64 MiB, the manifest to 1 MiB and the signature
to 4 KiB.

## Release selection

The build tool writes `releases/<appId>.versions.json` with a package record
for each available version. The [server](../mini_app_server/README.md#http-api)
publishes one selected version at `releases/<appId>.json`. The SDK resolves
a relative `packageUrl` against that release document's URL.
