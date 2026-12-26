import 'units.dart';

/// A run of chapter/episode numbers missing between two present units.
class UnitGap {
  const UnitGap({
    required this.from,
    required this.to,
    required this.after,
    required this.before,
  });

  /// First missing whole number in the run, inclusive.
  final int from;

  /// Last missing whole number in the run, inclusive.
  final int to;

  /// Number of the present unit just before the gap.
  final double after;

  /// Number of the present unit just after the gap.
  final double before;

  int get count => to - from + 1;

  /// Stable key used by the chapter picker row.
  String get key => '$from-$to';

  @override
  String toString() => 'UnitGap($from..$to after $after before $before)';
}

/// Finds holes in a work's chapter numbering so re-numbered, missing or
/// half-numbered releases (prologues, `.5` extras) do not pass unnoticed.
///
/// Leading gaps are deliberately ignored: many sources start at a later
/// chapter (e.g. a scanlation pickup at 50) or number the prologue `0`, and
/// flagging that as missing content would be noise rather than signal.
abstract final class UnitGapRadar {
  static List<UnitGap> scan(Iterable<MediaUnit> units) {
    final numbers = <double>{
      for (final unit in units)
        if (unit.number.isFinite && unit.number >= 0) unit.number,
    }.toList()
      ..sort();
    if (numbers.length < 2) return const [];

    final gaps = <UnitGap>[];
    for (var i = 1; i < numbers.length; i++) {
      final after = numbers[i - 1];
      final before = numbers[i];
      final first = after.floor() + 1;
      final last = before.ceil() - 1;
      if (last < first) continue;
      // A present `.5` extra between two missing whole numbers (6, 7.5, 9)
      // still reads as the single hole "7–8" to a reader.
      if (gaps.isNotEmpty && gaps.last.to + 1 == first) {
        final previous = gaps.removeLast();
        gaps.add(UnitGap(
          from: previous.from,
          to: last,
          after: previous.after,
          before: before,
        ));
      } else {
        gaps.add(UnitGap(from: first, to: last, after: after, before: before));
      }
    }
    return gaps;
  }
}
