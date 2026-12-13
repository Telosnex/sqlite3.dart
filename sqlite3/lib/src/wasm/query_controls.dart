import 'dart:js_interop';

import '../database.dart';
import '../implementation/database.dart';
import '../text_stream.dart';
import 'bindings.dart';
import 'injected_values.dart';

extension type _Controls(JSObject exports) {
  @JS('dart_sqlite3_authorizer')
  external int authorize(int db, int enable);
  @JS('dart_sqlite3_progress')
  external void progress(int db, int interval);
  @JS('dart_sqlite3_stream')
  external int stream(int db, int orderMask);
  @JS('sqlite3_limit')
  external int limit(int db, int category, int value);
}

/// Synchronous controls for owned connections in the Telosnex WASM build.
/// Close the database after the last statement to release its callbacks.
extension WasmQueryControls on CommonDatabase {
  WasmDatabase get _owned {
    final impl = this as DatabaseImplementation;
    impl.ensureOpen();
    if (impl.isBorrowed) throw StateError('Expected an owned connection');
    return impl.database as WasmDatabase;
  }

  /// Registers dart_stream on a disposable query connection only.
  void installTextStream(SqliteTextStream source, {int orderMask = 0}) {
    final raw = _owned;
    final hooks = raw.bindings.callbacks.textStreams;
    if (hooks.containsKey(raw.db)) throw StateError('Stream already installed');
    if (_Controls(raw.bindings.instance.exports).stream(
          raw.db,
          RangeError.checkValueInInterval(orderMask, 0, 0xffff, 'orderMask'),
        ) !=
        0) {
      throw StateError('Stream installation failed');
    }
    hooks[raw.db] = source;
  }

  void setAuthorizer(WasmAuthorizer? allow) {
    final raw = _owned;
    final result = _Controls(
      raw.bindings.instance.exports,
    ).authorize(raw.db, allow == null ? 0 : 1);
    if (result != 0) throw StateError('SQLite authorizer installation failed');
    final hooks = raw.bindings.callbacks.authorizers;
    if (allow == null) {
      hooks.remove(raw.db);
    } else {
      hooks[raw.db] = allow;
    }
  }

  void setProgressHandler(bool Function()? stop, {int interval = 1000}) {
    RangeError.checkValueInInterval(interval, 1, 0x7fffffff, 'interval');
    final raw = _owned;
    _Controls(
      raw.bindings.instance.exports,
    ).progress(raw.db, stop == null ? 0 : interval);
    final hooks = raw.bindings.callbacks.progressHandlers;
    if (stop == null) {
      hooks.remove(raw.db);
    } else {
      hooks[raw.db] = stop;
    }
  }

  int limit(int category, [int value = -1]) {
    RangeError.checkValueInInterval(category, 0, 0x7fffffff, 'category');
    RangeError.checkValueInInterval(value, -1, 0x7fffffff, 'value');
    final raw = _owned;
    return _Controls(
      raw.bindings.instance.exports,
    ).limit(raw.db, category, value);
  }
}
