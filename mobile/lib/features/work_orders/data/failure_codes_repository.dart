import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FailureCode {
  final String code;
  final String nameAr;
  final String nameEn;
  final String category;
  final bool isActive;

  const FailureCode({
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.category,
    this.isActive = true,
  });

  String label(bool isArabic) => isArabic ? nameAr : nameEn;

  factory FailureCode.fromJson(Map<String, dynamic> json) {
    return FailureCode(
      code: (json['code'] ?? '').toString(),
      nameAr: (json['name_ar'] ?? json['nameAr'] ?? '').toString(),
      nameEn: (json['name_en'] ?? json['nameEn'] ?? '').toString(),
      category: (json['category'] ?? 'other').toString(),
      isActive: json['is_active'] as bool? ?? json['isActive'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'name_ar': nameAr,
        'name_en': nameEn,
        'category': category,
        'is_active': isActive,
      };
}

typedef FetchFailureCodesRemote = Future<List<Map<String, dynamic>>> Function();

class FailureCodesRepository {
  static const String boxName = 'failure_codes_catalog';
  static const String _key = 'codes';

  static const List<FailureCode> defaults = [
    FailureCode(code: 'MECH-BRG', nameAr: 'تلف رولمان بلي', nameEn: 'Bearing failure', category: 'mechanical'),
    FailureCode(code: 'MECH-BELT', nameAr: 'سير مقطوع/مرتخي', nameEn: 'Belt broken/loose', category: 'mechanical'),
    FailureCode(code: 'MECH-GEAR', nameAr: 'عطل جيربوكس', nameEn: 'Gearbox failure', category: 'mechanical'),
    FailureCode(code: 'MECH-ALIGN', nameAr: 'عدم استقامة', nameEn: 'Misalignment', category: 'mechanical'),
    FailureCode(code: 'ELEC-MOTOR', nameAr: 'عطل موتور', nameEn: 'Motor failure', category: 'electrical'),
    FailureCode(code: 'ELEC-DRIVE', nameAr: 'عطل إنفرتر/درايف', nameEn: 'Inverter/drive fault', category: 'electrical'),
    FailureCode(code: 'ELEC-SENSOR', nameAr: 'عطل حساس', nameEn: 'Sensor fault', category: 'electrical'),
    FailureCode(code: 'ELEC-PLC', nameAr: 'عطل PLC/تحكم', nameEn: 'PLC/control fault', category: 'electrical'),
    FailureCode(code: 'HYD-LEAK', nameAr: 'تسريب هيدروليك', nameEn: 'Hydraulic leak', category: 'hydraulic'),
    FailureCode(code: 'PNEU-AIR', nameAr: 'ضغط هواء', nameEn: 'Air pressure fault', category: 'pneumatic'),
    FailureCode(code: 'PROC-WIREBRK', nameAr: 'قطع سلك', nameEn: 'Wire break', category: 'process'),
    FailureCode(code: 'PROC-TEMP', nameAr: 'حرارة خارج الحد', nameEn: 'Temperature out of range', category: 'process'),
    FailureCode(code: 'OTHER', nameAr: 'أخرى', nameEn: 'Other', category: 'other'),
  ];

  final FetchFailureCodesRemote? _fetchRemote;

  FailureCodesRepository({FetchFailureCodesRemote? fetchRemote})
      : _fetchRemote = fetchRemote;

  Future<Box<dynamic>?> _openBox() async {
    try {
      if (Hive.isBoxOpen(boxName)) return Hive.box<dynamic>(boxName);
      return await Hive.openBox<dynamic>(boxName);
    } catch (_) {
      return null;
    }
  }

  Future<List<FailureCode>> _readCached() async {
    try {
      final box = await _openBox();
      if (box == null) return const [];
      final raw = box.get(_key);
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((m) => FailureCode.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.isActive)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> _defaultFetch() async {
    final rows = await Supabase.instance.client
        .from('failure_codes')
        .select('code, name_ar, name_en, category, is_active')
        .eq('is_active', true)
        .order('code');
    return (rows as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<FailureCode>> getAll({bool refresh = false}) async {
    final cached = await _readCached();
    if (!refresh && cached.isNotEmpty) return cached;
    try {
      final rows = await (_fetchRemote ?? _defaultFetch)();
      final parsed = rows
          .map(FailureCode.fromJson)
          .where((c) => c.isActive)
          .toList();
      if (parsed.isNotEmpty) {
        try {
          final box = await _openBox();
          if (box != null) {
            await box.put(_key, parsed.map((c) => c.toJson()).toList());
          }
        } catch (_) {}
        return parsed;
      }
      return cached.isNotEmpty ? cached : defaults;
    } catch (_) {
      return cached.isNotEmpty ? cached : defaults;
    }
  }

  static FailureCode? findDefaultByCode(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    for (final c in defaults) {
      if (c.code == code.trim()) return c;
    }
    return null;
  }
}
