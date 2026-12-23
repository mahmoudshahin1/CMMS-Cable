/// What happens to an order in the field: why it waits, what kind of work it is.
/// The same lists are in the database and in `web/src/lib/field.ts`.
typedef FieldChoice = ({String code, String ar, String en, bool outside});

/// [FieldChoice.outside]: the time is not maintenance's own.
const List<FieldChoice> holdReasons = [
  (code: 'spare_part', ar: 'مستنية قطعة غيار', en: 'Waiting for a spare part', outside: true),
  (code: 'purchase', ar: 'مستنية شراء', en: 'Waiting for a purchase', outside: true),
  (code: 'making', ar: 'بتتصنع في المخرطة', en: 'Being made in the workshop', outside: true),
  (code: 'material', ar: 'نقص خامة عند التصنيع', en: 'The maker is short of material', outside: true),
  (code: 'decision', ar: 'مستنية قرار أو إجراء', en: 'Waiting for a decision', outside: false),
  (code: 'technician_busy', ar: 'الفني على شغلانة تانية', en: 'The technician is on another job', outside: false),
];

const List<FieldChoice> workKinds = [
  (code: 'repair', ar: 'إصلاح', en: 'Repair', outside: false),
  (code: 'machining', ar: 'خراطة وتصنيع', en: 'Turning and making', outside: false),
  (code: 'welding', ar: 'لحام', en: 'Welding', outside: false),
  (code: 'other', ar: 'شغل تاني', en: 'Other work', outside: false),
];

String? _label(List<FieldChoice> list, String? code, bool isAr) {
  for (final c in list) {
    if (c.code == code) return isAr ? c.ar : c.en;
  }
  return null;
}

String? holdLabel(String? code, {required bool isAr}) => _label(holdReasons, code, isAr);
String? workKindLabel(String? code, {required bool isAr}) => _label(workKinds, code, isAr);

/// The percent sign stays after the number in Arabic text too.
String partialLabel(int percent, {required bool isAr}) => isAr ? 'شغالة جزئي \u200e$percent%' : 'Running at $percent%';

String specialtyLabel(String? code, {required bool isAr}) => switch ((code ?? '').toLowerCase()) {
      'mechanical' => isAr ? 'ميكانيكا' : 'Mechanical',
      'electrical' => isAr ? 'كهرباء' : 'Electrical',
      'both' => isAr ? 'ميكانيكا وكهرباء' : 'Both trades',
      'welding' => isAr ? 'لحام' : 'Welding',
      'machining' => isAr ? 'خراطة وتصنيع' : 'Turning and making',
      _ => '',
    };

/// One technician and what is on them now.
class TechnicianLoad {
  final String id;
  final String name;
  final String specialty;
  final int orders;

  /// Codes of the orders they are working on; empty when free.
  final String workingOn;
  const TechnicianLoad({required this.id, required this.name, this.specialty = '', this.orders = 0, this.workingOn = ''});

  factory TechnicianLoad.fromRow(Map<String, dynamic> row) => TechnicianLoad(
        id: row['id'] as String,
        name: row['full_name'] as String? ?? '',
        specialty: row['specialty'] as String? ?? '',
        orders: (row['orders'] as num?)?.toInt() ?? 0,
        workingOn: row['working_on'] as String? ?? '',
      );

  bool get isBusy => workingOn.isNotEmpty;

  String text({required bool isAr}) {
    if (isBusy) return isAr ? 'مشغول على $workingOn' : 'Busy on $workingOn';
    if (orders == 0) return isAr ? 'فاضي' : 'Free';
    if (!isAr) return '$orders waiting';
    return switch (orders) {
      1 => 'عليه بلاغ واحد',
      2 => 'عليه بلاغين',
      < 11 => 'عليه $orders بلاغات',
      _ => 'عليه $orders بلاغ',
    };
  }
}
