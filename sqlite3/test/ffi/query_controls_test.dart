@Tags(['ffi'])
library;

import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

Matcher _error(int code) =>
    throwsA(isA<SqliteException>().having((e) => e.resultCode, 'code', code));

void main() {
  late Database db;
  setUp(() {
    db = sqlite3.openInMemory();
    addTearDown(db.close);
  });
  test('the fork builds MC with runtime depth checks', () {
    expect(
      db.select('SELECT sqlite3mc_version()').single.values.single,
      endsWith(' 2.8.0'),
    );
    const depth = 3; // SQLITE_LIMIT_EXPR_DEPTH
    expect(db.limit(depth, 16), greaterThanOrEqualTo(16));
    expect(db.limit(depth), 16);
    expect(
      () => db.select('SELECT ${'1+' * 20}1'),
      _error(SqlError.SQLITE_ERROR),
    );
    expect(() => db.limit(depth, 1 << 32), throwsRangeError);
  });
  test('view origin, direct access, replacement and uninstall', () {
    db.execute(
      'CREATE TABLE items(value TEXT); INSERT INTO items VALUES (\'ok\'); CREATE TEMP VIEW messages AS SELECT value AS text FROM main.items',
    );
    db.setAuthorizer(
      (op, name, column, schema, source) => switch (op) {
        21 => true, // SQLITE_SELECT
        20 when schema == 'temp' => name == 'messages' && column == 'text',
        20 when schema == 'main' =>
          source == 'messages' && name == 'items' && column == 'value',
        _ => false,
      },
    );
    expect(db.select('SELECT text FROM messages').single['text'], 'ok');
    for (final sql in [
      'SELECT value FROM items',
      'PRAGMA user_version',
      'DELETE FROM items',
    ]) {
      expect(() => db.execute(sql), _error(SqlError.SQLITE_AUTH));
    }
    expect(db.leak, throwsStateError);
    db.setAuthorizer((op, a, b, c, d) => throw StateError('fail closed'));
    expect(() => db.select('SELECT 1'), _error(SqlError.SQLITE_AUTH));
    db.setAuthorizer(null);
    expect(db.select('SELECT value FROM items'), hasLength(1));
  });
  test('progress callback interrupts and leaves the connection reusable', () {
    var calls = 0;
    db.setProgressHandler(() => ++calls >= 10, interval: 100);
    expect(
      () => db.select(
        'WITH RECURSIVE t(n) AS (VALUES(0) UNION ALL SELECT n+1 FROM t WHERE n<10000) SELECT sum(n) FROM t',
      ),
      _error(SqlError.SQLITE_INTERRUPT),
    );
    expect(calls, 10);
    db.setProgressHandler(() => throw StateError('fail closed'), interval: 1);
    expect(() => db.select('SELECT 1'), _error(SqlError.SQLITE_INTERRUPT));
    db.setProgressHandler(null);
    expect(db.select('SELECT 1'), hasLength(1));
    db.setAuthorizer((op, a, b, c, d) => true);
    db.setProgressHandler(() => false);
    db.close();
    expect(() => db.setAuthorizer(null), throwsStateError);
    expect(() => db.limit(3), throwsStateError);
  });
}
