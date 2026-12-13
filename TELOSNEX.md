# Telosnex native SQLite

Use `sqlite3/` from a commit on `telosnex_main` and set the root pubspec:

```yaml
hooks:
  user_defines:
    sqlite3:
      source: telosnex-sqlite3mc
```

This builds `sqlite3mc` from source with authorization, progress callbacks
and runtime limits. `source: sqlite3mc` still selects upstream binaries.
The hook keeps the same asset ID and library name. WASM is separate.

`Database.setAuthorizer`, `setProgressHandler` and `limit` are native APIs,
not a query policy. Use an owned connection and close it on its isolate.
Install hooks before preparing statements and leave them installed through
execution. SQLite can prepare a statement again in `sqlite3_step`.

## Updating the cipher

The two unmodified files `sqlite3mc_amalgamation.{c,h}` in `sqlite3/src/sqlite3mc`
come from [2.8.0, SQLite 3.54.1](https://github.com/utelle/SQLite3MultipleCiphers/releases/download/v2.8.0/sqlite3mc-2.8.0-sqlite-3.54.1-amalgamation.zip).
Archive SHA-256: `426d5f6c1800f6da21bb2f6b8c1ec8f7cd219b48bc4d54319859e5c345444c0f`.
Check the archive against the GitHub release digest before replacing the files.
Copy `LICENSE`, `LICENSE.spdx` and `licenses/` from the matching tag. Refresh
`sqlite3/LICENSE` with the notices for Flutter. Update the version assertion.

Do not use MC 2.7.0 or 2.7.1: the VFS short-read fix is in upstream PR 316.
Run `dart pub get` here, then in `sqlite3/` run:

```sh
dart test test/ffi/query_controls_test.dart test/ffi/encryption_test.dart
```

Also run the consuming app's fresh encrypted-store regression on macOS and
Linux ARM64 before moving its dependency pin.

## Web query database

From the repository root, with WASI SDK 35:

```sh
dart sqlite3_wasm_build/tool/build_query_wasm.dart /path/to/wasi-sdk /tmp/chat_query.wasm
```

This uses the pinned SQLite3MC source and no network downloads. The query
module caps linear memory at 64 MiB. It is separate from the OPFS module.
Use `WasmSqlite3` with the in-memory VFS. The `WasmQueryControls` extension
mirrors the native hooks. Close each owned database explicitly. Older modules
can still run ordinary queries but lack these exports.

## Read-only virtual tables

`installTextStream` registers the one-pass `dart_stream` module on a new,
disposable database. Define 1–16 bare column names with trusted SQL, e.g.
`CREATE VIRTUAL TABLE items USING dart_stream(id, label)`. All columns have
TEXT affinity. The callback can use column bits and binary literal hints to
reduce work. SQLite rechecks each predicate. Set a column bit in `orderMask` only when
the cursor implements both binary sort directions exactly. A second scan
fails. A callback exception aborts the statement.

The module removes other connection-local modules. SQLite can still resolve
built-ins. Authorize reads separately. Finalize statements, release the source
cursor, and close the disposable database on the same thread.
