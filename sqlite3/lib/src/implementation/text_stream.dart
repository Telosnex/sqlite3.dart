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
  stream.start(flags & 0xffff, constraints, switch (flags >> 16) {
    1 => false,
    2 => true,
    _ => null,
  });
}
