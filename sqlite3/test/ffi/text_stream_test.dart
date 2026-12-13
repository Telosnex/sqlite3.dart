@Tags(['ffi'])
library;

import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

class _Rows implements SqliteTextStream {
  int position = 0;
  int reads = 0;
  late int used;
  late List<StreamConstraint> filters;
  late bool? order;
  @override
  void start(int columns, List<StreamConstraint> hints, bool? descending) {
    used = columns;
    filters = hints;
    order = descending;
  }

  @override
  bool moveNext() => ++position <= 3;
  @override
  String column(int index) {
    reads++;
    if (index == 1) throw StateError('sensitive');
    return 'row${order == true ? 4 - position : position}';
  }
}

void main() {
  late Database db;
  late _Rows rows;
  setUp(() {
    db = sqlite3.openInMemory();
    addTearDown(db.close);
    rows = _Rows();
    db.installTextStream(rows, orderColumn: 0);
    db.execute(
      'CREATE VIRTUAL TABLE data USING dart_stream(a,b); CREATE TEMP VIEW messages AS SELECT a,b FROM main.data;',
    );
  });
  test('count never calls xColumn; no rescans', () {
    expect(db.select('select count(*) from messages').single.values.single, 3);
    expect(rows.reads, 0);
    expect(rows.used, 0);
    expect(
      () => db.select('select * from data'),
      throwsA(isA<SqliteException>()),
    );
    expect(db.leak, throwsStateError);
  });
  test('provides typed binary hints and order, stops at LIMIT', () {
    expect(
      db
          .select(
            "SELECT a FROM messages WHERE a>='row1' AND a!='r' ORDER BY a DESC LIMIT 1",
          )
          .single['a'],
      'row3',
    );
    expect(rows.used, 1);
    expect(rows.position, 1);
    expect(rows.filters.single.comparison, StreamComparison.greaterOrEqual);
    expect(rows.filters.single.value, 'row1');
  });
  test('does not push NOCASE or IN', () {
    expect(
      db.select(
        "SELECT a FROM messages WHERE a COLLATE NOCASE='ROW1' AND a IN ('row1','row2')",
      ),
      hasLength(1),
    );
    expect(rows.filters, isEmpty);
  });
  test('callback exceptions abort without leaking content', () {
    expect(
      () => db.select('select b from data'),
      throwsA(
        isA<SqliteException>().having(
          (e) => e.message,
          'message',
          isNot(contains('sensitive')),
        ),
      ),
    );
  });
}
