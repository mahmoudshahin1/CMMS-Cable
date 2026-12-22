import 'package:equatable/equatable.dart';

enum PeriodKind { today, week, month, lastMonth, custom }

/// Whole days: from the start of [from] up to, not including, [to].
class ReportPeriod extends Equatable {
  final PeriodKind kind;
  final DateTime from;
  final DateTime to;

  const ReportPeriod._(this.kind, this.from, this.to);

  factory ReportPeriod.of(PeriodKind kind, [DateTime? now]) {
    final n = now ?? DateTime.now();
    final tomorrow = DateTime(n.year, n.month, n.day + 1);
    // The work week starts on Saturday, as on the web.
    final sinceSaturday = (n.weekday + 1) % 7;
    return switch (kind) {
      PeriodKind.week => ReportPeriod._(kind, DateTime(n.year, n.month, n.day - sinceSaturday), tomorrow),
      PeriodKind.month => ReportPeriod._(kind, DateTime(n.year, n.month), tomorrow),
      PeriodKind.lastMonth => ReportPeriod._(kind, DateTime(n.year, n.month - 1), DateTime(n.year, n.month)),
      PeriodKind.today || PeriodKind.custom =>
        ReportPeriod._(kind, DateTime(n.year, n.month, n.day), tomorrow),
    };
  }

  /// Both days are included.
  factory ReportPeriod.days(DateTime first, DateTime last) => ReportPeriod._(
        PeriodKind.custom,
        DateTime(first.year, first.month, first.day),
        DateTime(last.year, last.month, last.day + 1),
      );

  DateTime get lastDay => DateTime(to.year, to.month, to.day - 1);

  /// Today is inside the period, so a machine's status now says something about it.
  bool get reachesToday => to.isAfter(DateTime.now());

  @override
  List<Object?> get props => [kind, from, to];
}
