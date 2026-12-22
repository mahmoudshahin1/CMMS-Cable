/// Requests that are not breakdowns, on a path the admin draws.
class RequestField {
  final String key;
  final String ar;
  final String en;

  /// text, long, number, date or choice.
  final String type;
  final List<String> options;
  final bool required;

  /// Empty: asked when sending. Otherwise the code of the step that asks it.
  final String step;
  const RequestField({
    required this.key,
    required this.ar,
    required this.en,
    required this.type,
    required this.options,
    required this.required,
    required this.step,
  });

  factory RequestField.fromJson(Map<String, dynamic> j) => RequestField(
        key: '${j['key']}',
        ar: '${j['ar'] ?? ''}',
        en: '${j['en'] ?? ''}',
        type: '${j['type'] ?? 'text'}',
        options: [for (final o in (j['options'] as List? ?? const [])) '$o'],
        required: j['required'] == true,
        step: '${j['step'] ?? ''}',
      );

  String label(bool isArabic) => isArabic || en.isEmpty ? ar : en;
}

class RequestStep {
  final String id;
  final String code;
  final int position;
  final String nameAr;
  final String nameEn;
  final String actor;

  /// inside, outside, or null for every request.
  final String? route;
  final bool asksRoute;
  final bool noteRequired;
  final double? hours;
  const RequestStep({
    required this.id,
    required this.code,
    required this.position,
    required this.nameAr,
    required this.nameEn,
    required this.actor,
    this.route,
    this.asksRoute = false,
    this.noteRequired = false,
    this.hours,
  });

  factory RequestStep.fromJson(Map<String, dynamic> j) => RequestStep(
        id: '${j['id']}',
        code: '${j['code']}',
        position: (j['position'] as num).toInt(),
        nameAr: '${j['name_ar']}',
        nameEn: '${j['name_en'] ?? ''}',
        actor: '${j['actor']}',
        route: j['route'] as String?,
        asksRoute: j['asks_route'] == true,
        noteRequired: j['note_required'] == true,
        hours: (j['hours'] as num?)?.toDouble(),
      );

  String name(bool isArabic) => isArabic || nameEn.isEmpty ? nameAr : nameEn;
}

class RequestUnit {
  final String id;
  final String label;
  const RequestUnit(this.id, this.label);
}

class RequestFlow {
  final String id;
  final String code;
  final String nameAr;
  final String nameEn;
  final String icon;

  /// active, trial (admin only), soon or hidden.
  final String status;

  /// machine, unit or none.
  final String target;
  final List<RequestField> fields;
  final List<RequestStep> steps;
  final List<RequestUnit> units;
  const RequestFlow({
    required this.id,
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.icon,
    required this.status,
    required this.target,
    required this.fields,
    required this.steps,
    required this.units,
  });

  factory RequestFlow.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> rows(String key) =>
        [for (final r in (j[key] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
    return RequestFlow(
      id: '${j['id']}',
      code: '${j['code']}',
      nameAr: '${j['name_ar']}',
      nameEn: '${j['name_en'] ?? ''}',
      icon: '${j['icon'] ?? ''}',
      status: '${j['status']}',
      target: '${j['target']}',
      fields: rows('fields').map(RequestField.fromJson).toList(),
      steps: rows('steps').map(RequestStep.fromJson).toList()..sort((a, b) => a.position.compareTo(b.position)),
      units: [
        for (final u in rows('units'))
          if (u['is_active'] == true)
            RequestUnit('${u['id']}', [u['code'], u['name'], u['location']].where((x) => '${x ?? ''}'.isNotEmpty).join(' - ')),
      ],
    );
  }

  String name(bool isArabic) => isArabic || nameEn.isEmpty ? nameAr : nameEn;

  /// The shared steps and those of the answer the request got.
  List<RequestStep> stepsFor(String? route) => [for (final s in steps) if (s.route == null || s.route == route) s];
}

class RequestItem {
  final String id;
  final String code;
  final String flowId;
  final String? department;
  final String? machineId;
  final String title;
  final String description;
  final Map<String, dynamic> data;
  final bool urgent;
  final String? route;

  /// open, done, rejected or cancelled.
  final String status;
  final String? stepId;
  final DateTime stepSince;
  final DateTime createdAt;
  final String? createdBy;
  const RequestItem({
    required this.id,
    required this.code,
    required this.flowId,
    this.department,
    this.machineId,
    required this.title,
    required this.description,
    required this.data,
    required this.urgent,
    this.route,
    required this.status,
    this.stepId,
    required this.stepSince,
    required this.createdAt,
    this.createdBy,
  });

  factory RequestItem.fromJson(Map<String, dynamic> j) => RequestItem(
        id: '${j['id']}',
        code: '${j['code']}',
        flowId: '${j['flow_id']}',
        department: j['department'] as String?,
        machineId: j['machine_id'] as String?,
        title: '${j['title']}',
        description: '${j['description'] ?? ''}',
        data: Map<String, dynamic>.from(j['data'] as Map? ?? const {}),
        urgent: j['urgent'] == true,
        route: j['route'] as String?,
        status: '${j['status']}',
        stepId: j['step_id'] as String?,
        stepSince: DateTime.parse('${j['step_since']}').toLocal(),
        createdAt: DateTime.parse('${j['created_at']}').toLocal(),
        createdBy: j['created_by'] as String?,
      );

  bool get isOpen => status == 'open';
  bool isLate(RequestStep? step) =>
      isOpen && step?.hours != null && DateTime.now().difference(stepSince).inMinutes > step!.hours! * 60;
}

class RequestEvent {
  final String action;
  final String stepName;
  final String note;
  final String actor;
  final DateTime at;
  const RequestEvent({required this.action, required this.stepName, required this.note, required this.actor, required this.at});
}

class RequestOverview {
  final List<RequestFlow> flows;
  final List<RequestItem> items;
  final Set<String> waitingForMe;
  final Set<String> sendable;
  const RequestOverview({required this.flows, required this.items, required this.waitingForMe, required this.sendable});
}
