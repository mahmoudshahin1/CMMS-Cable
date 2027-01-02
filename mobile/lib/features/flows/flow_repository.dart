import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One thing a flow asks somebody: to agree or refuse, or to do something.
class FlowQuestion {
  final Map<String, dynamic> _row;
  FlowQuestion(Map<String, dynamic> row) : _row = row;

  String get id => '${_row['id']}';
  bool get isTask => _row['kind'] == 'task';
  bool get waiting => _row['status'] == 'waiting';
  bool get refused => _row['answer'] == 'no';
  bool get mine => _row['mine'] == true;
  bool get noteRequired => _row['note_required'] == true;
  String? get by => _row['by'] as String?;
  String get note => '${_row['note'] ?? ''}';
  DateTime? get answeredAt => _time('at');
  DateTime? get dueAt => _time('due_at');
  bool get late => waiting && (_row['late'] == true || (dueAt?.isBefore(DateTime.now()) ?? false));

  /// Those who agreed already, when everybody has to.
  List<String> get agreed => [for (final v in _row['votes'] as List? ?? const []) '${(v as Map)['by'] ?? ''}'];

  /// "yes", "no" and "done": only what the drawing leads somewhere with.
  bool takes(String answer) => (_row['answers'] as List? ?? const []).contains(answer);

  String title(bool isArabic) => _text('title', isArabic);
  String text(bool isArabic) => _text('text', isArabic);

  /// What it is about; only in [FlowRepository.mine].
  String get subject => '${_row['subject'] ?? ''}';
  String get subjectId => '${_row['subject_id'] ?? ''}';
  /// Put to this person. An admin also sees the questions of others, and may answer them.
  bool get asked => _row['asked'] != false;
  String get details => '${(_row['about'] as Map?)?['details'] ?? ''}';
  bool get onTrial => _row['trial'] == true;
  String flow(bool isArabic) => _text('flow', isArabic);
  String get about {
    final facts = _row['about'] as Map? ?? const {};
    return [for (final k in const ['code', 'machine_name', 'title']) '${facts[k] ?? ''}'].where((s) => s.isNotEmpty).join(' · ');
  }

  String _text(String key, bool isArabic) {
    final ar = '${_row['${key}_ar'] ?? ''}';
    final en = '${_row['${key}_en'] ?? ''}';
    return isArabic ? (ar.isEmpty ? en : ar) : (en.isEmpty ? ar : en);
  }

  DateTime? _time(String key) => DateTime.tryParse('${_row[key] ?? ''}')?.toLocal();
}

/// What the flows the admin draws ask. Who may answer is decided by the server.
class FlowRepository {
  const FlowRepository();
  static const _timeout = Duration(seconds: 12);

  SupabaseClient get _db => Supabase.instance.client;
  List<FlowQuestion> _list(dynamic rows) =>
      [for (final r in rows as List? ?? const []) FlowQuestion(Map<String, dynamic>.from(r as Map))];

  /// What was asked about one report ("order", "internal_stop" or "request").
  Future<List<FlowQuestion>> about(String subject, String id) async {
    final runs = await _db.rpc('rpc_flow_of', params: {'p_subject': subject, 'p_id': id}).timeout(_timeout);
    return [for (final run in runs as List? ?? const []) ..._list((run as Map)['tasks'])];
  }

  Future<List<FlowQuestion>> mine() async => _list(await _db.rpc('rpc_my_flow_tasks').timeout(_timeout));

  Future<void> answer(String id, String answer, String note) =>
      _db.rpc('rpc_flow_answer', params: {'p_task_id': id, 'p_answer': answer, 'p_note': note.trim()}).timeout(_timeout);
}

/// What waits for the signed-in person's answer, for the home page and its own page.
class MyAnswers extends ChangeNotifier {
  MyAnswers({this.repository = const FlowRepository()});

  static final MyAnswers instance = MyAnswers();

  final FlowRepository repository;
  List<FlowQuestion> items = const [];

  /// How many are really this person's.
  int get count => items.where((q) => q.asked).length;
  int _asked = 0;

  Future<void> refresh() async {
    final asked = ++_asked;
    final found = await repository.mine();
    if (asked != _asked) return;
    items = found;
    notifyListeners();
  }

  /// In the background: no connection leaves what is known.
  Future<void> tryRefresh() async {
    try {
      await refresh();
    } catch (e) {
      debugPrint('my answers: $e');
    }
  }

  /// At sign-out.
  void clear() {
    _asked++;
    if (items.isEmpty) return;
    items = const [];
    notifyListeners();
  }
}
