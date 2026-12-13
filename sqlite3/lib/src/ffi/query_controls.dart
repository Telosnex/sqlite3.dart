// Handwritten alongside ffigen. Link only to the native asset that owns db.
part of 'bindings.dart';

const _kAsset = 'package:sqlite3/src/ffi/libsqlite3.g.dart';

typedef _Authorizer =
    Int Function(
      Pointer<Void>,
      Int,
      Pointer<sqlite3_char>,
      Pointer<sqlite3_char>,
      Pointer<sqlite3_char>,
      Pointer<sqlite3_char>,
    );
typedef _Progress = Int Function(Pointer<Void>);

@Native<
  Int Function(
    Pointer<sqlite3>,
    Pointer<NativeFunction<_Authorizer>>,
    Pointer<Void>,
  )
>(assetId: _kAsset, symbol: 'sqlite3_set_authorizer')
external int _setAuthorizer(
  Pointer<sqlite3> db,
  Pointer<NativeFunction<_Authorizer>> callback,
  Pointer<Void> context,
);

@Native<
  Void Function(
    Pointer<sqlite3>,
    Int,
    Pointer<NativeFunction<_Progress>>,
    Pointer<Void>,
  )
>(assetId: _kAsset, symbol: 'sqlite3_progress_handler')
external void _setProgress(
  Pointer<sqlite3> db,
  int interval,
  Pointer<NativeFunction<_Progress>> callback,
  Pointer<Void> context,
);

@Native<Int Function(Pointer<sqlite3>, Int, Int)>(
  assetId: _kAsset,
  symbol: 'sqlite3_limit',
)
external int _limit(Pointer<sqlite3> db, int category, int value);

extension QueryHooks on FfiDatabase {
  int limit(int category, int value) => _limit(db, category, value);

  void installAuthorizer(
    bool Function(int, String?, String?, String?, String?)? allow,
  ) {
    final next = allow == null
        ? null
        : (NativeCallable<_Authorizer>.isolateLocal(
            (
              Pointer<Void> _,
              int action,
              Pointer<sqlite3_char> a,
              Pointer<sqlite3_char> b,
              Pointer<sqlite3_char> schema,
              Pointer<sqlite3_char> source,
            ) =>
                allow(
                  action,
                  a.readNullableString(),
                  b.readNullableString(),
                  schema.readNullableString(),
                  source.readNullableString(),
                )
                ? 0
                : 1,
            exceptionalReturn: 1,
          )..keepIsolateAlive = false);
    try {
      final rc = _setAuthorizer(db, next?.nativeFunction ?? nullptr, nullptr);
      if (rc != SqlError.SQLITE_OK) {
        throw SqliteException(
          extendedResultCode: rc,
          message: 'Could not install SQLite authorizer',
        );
      }
    } catch (_) {
      next?.close();
      rethrow;
    }
    _replace(_authorizer, next);
    _authorizer = next;
  }

  void installProgressHandler(int interval, bool Function()? interrupt) {
    final next = interrupt == null
        ? null
        : (NativeCallable<_Progress>.isolateLocal(
            (Pointer<Void> _) => interrupt() ? 1 : 0,
            exceptionalReturn: 1,
          )..keepIsolateAlive = false);
    try {
      _setProgress(db, interval, next?.nativeFunction ?? nullptr, nullptr);
    } catch (_) {
      next?.close();
      rethrow;
    }
    _replace(_progress, next);
    _progress = next;
  }

  void _replace(NativeCallable? previous, NativeCallable? next) {
    if (previous != null) {
      _functions._callables.remove(previous);
      previous.close();
    }
    next?.closeIn(_functions);
  }
}
