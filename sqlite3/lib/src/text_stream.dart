/// A single read-only scan for a disposable query database. Callbacks are
/// synchronous. Close any source statements in a finally block at the caller.
abstract interface class SqliteTextStream {
  /// [columns] is a bitmask. [order] is null unless an ordered scan was
  /// requested on a designated order column. The order must be exact.
  void start(int columns, List<StreamConstraint> hints, StreamOrder? order);
  bool moveNext();
  String column(int index);
}

enum StreamComparison { equal, less, lessOrEqual, greater, greaterOrEqual }

final class StreamConstraint {
  final int column;
  final StreamComparison comparison;
  final String value;
  const StreamConstraint(this.column, this.comparison, this.value);
}

final class StreamOrder {
  final int column;
  final bool descending;
  const StreamOrder(this.column, this.descending);
}
