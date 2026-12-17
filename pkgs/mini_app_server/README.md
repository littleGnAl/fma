# mini_app_server

This local Dart service publishes versions, handles rollbacks and serves
package downloads. It shares [protocol definitions](../mini_app_protocol/README.md)
with the CLI and SDK and can run independently of both.

## Start the server

After [building the examples](../../examples/mini_app_host/README.md#build-and-publish-manually),
run this command from the repository root.

```bash
./flutter/bin/cache/dart-sdk/bin/dart run pkgs/mini_app_server/bin/mini_app_server.dart \
  --repository examples/mini_app_host/build/mini_apps/debug/repository \
  --port 8088
```

- `--repository` is required. Use an absolute path or one relative to the
  working directory. The service reads `releases/*.versions.json` at startup
  and serves the referenced files under `packages/`. It needs neither
  `build.json` nor a compiler.
- `--port` defaults to `8088`. Use `0` to request a free port. The server binds
  to IPv4 loopback and prints `READY http://127.0.0.1:<port>/` when ready.
- `--help` lists the available options.

## HTTP API

| Request | Result |
| --- | --- |
| `GET /health` | Readiness check. |
| `GET /releases/<appId>.json` | Schema 1 release metadata with `Cache-Control: no-store`. Unknown or unpublished apps return 404. |
| `GET /packages/<name>` | A cataloged file with immutable caching. Unlisted files and paths resolving outside the repository return 404. |
| `POST /_admin/<appId>/active?version=<version>` | Selects an existing version. Unknown apps return 404 and unknown versions return 400. Failed requests leave the current selection intact. |

Publish Example A from a second terminal.

```bash
curl -fsS -X POST 'http://127.0.0.1:8088/_admin/example_a/active?version=1.0.0'
```

The service starts with every app unpublished and keeps a separate selection
for each app in memory. Republish after every restart. To roll back, select
another version with the same `POST` request. [Running sessions](../../docs/architecture.md#updates-and-offline-recovery)
keep their versions until they end.

Use this service for development only. It has no upload endpoint, persistent
state or production administration features. See the [example host](../../examples/mini_app_host/README.md)
for online and offline checks.

## Tests

Run `dart test` here with the pinned Dart SDK or `./tool/test.sh` from the
repository root. Tests exercise the command and HTTP API, including publication,
rollback, restarts, concurrent requests, downloads and path restrictions.
