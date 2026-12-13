import '../text_stream.dart';
import 'bindings.dart';

void startTextStream(
  SqliteTextStream stream,
  int flags,
  String plan,
  List<RawSqliteValue> args,
) {
  final constraints = <StreamConstraint>[];
  for (var i = 0; i < args.length; i++) {
    final op = switch (plan[2 * i + 1]) {
      '=' => StreamComparison.equal,
      '<' => StreamComparison.less,
      'l' => StreamComparison.lessOrEqual,
      '>' => StreamComparison.greater,
      'g' => StreamComparison.greaterOrEqual,
      _ => throw StateError('Invalid stream plan'),
    };
    constraints.add(
      StreamConstraint(
        plan.codeUnitAt(2 * i) - 97,
        op,
        args[i].sqlite3_value_text(),
      ),
    );
  }
  final column = ((flags >> 16) & 31) - 1;
  final order = column < 0
      ? null
      : StreamOrder(column, (flags & (1 << 21)) != 0);
  stream.start(flags & 0xffff, constraints, order);
}
