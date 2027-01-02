/// Arabic for a page that is drawn glyph by glyph (the PDF): the letters joined as they are
/// written, and the line in the order it is seen. The same rules as the web's `arabicText.ts`.
library;

// Presentation forms, in blocks that follow each other from U+FE80: the letter and how many
// forms it has (isolated, final, initial, medial).
const _blocks = <(String, int)>[
  ('ء', 1), ('آ', 2), ('أ', 2), ('ؤ', 2), ('إ', 2), ('ئ', 4), ('ا', 2), ('ب', 4), ('ة', 2), ('ت', 4), ('ث', 4),
  ('ج', 4), ('ح', 4), ('خ', 4), ('د', 2), ('ذ', 2), ('ر', 2), ('ز', 2), ('س', 4), ('ش', 4), ('ص', 4), ('ض', 4),
  ('ط', 4), ('ظ', 4), ('ع', 4), ('غ', 4), ('ف', 4), ('ق', 4), ('ك', 4), ('ل', 4), ('م', 4), ('ن', 4), ('ه', 4),
  ('و', 2), ('ى', 2), ('ي', 4),
];

/// Letters of names and loan words, which stand elsewhere.
const _more = <(String, int, int)>[
  ('پ', 0xfb56, 4), ('ڤ', 0xfb6a, 4), ('چ', 0xfb7a, 4), ('ژ', 0xfb8a, 2), ('ک', 0xfb8e, 4), ('گ', 0xfb92, 4), ('ی', 0xfbfc, 4),
];

/// Lam and the alef after it are one letter; isolated, then final.
const _lamAlef = {'آ': 0xfef5, 'أ': 0xfef7, 'إ': 0xfef9, 'ا': 0xfefb};

/// Letter to its first form and how many it has.
final Map<String, (int, int)> _forms = {
  for (final (i, (letter, count)) in _blocks.indexed)
    letter: (0xfe80 + _blocks.take(i).fold(0, (sum, b) => sum + b.$2), count),
  for (final (letter, at, count) in _more) letter: (at, count),
};

/// What a drawn form stands for, so that text copied or searched in the file is the text that was written.
final Map<String, String> _written = {
  for (final MapEntry(key: letter, value: (at, count)) in _forms.entries)
    for (var i = 0; i < count; i++) String.fromCharCode(at + i): letter,
  for (final MapEntry(key: alef, value: at) in _lamAlef.entries)
    for (final i in const [0, 1]) String.fromCharCode(at + i): 'ل$alef',
};

String writtenAs(String drawn) => _written[drawn] ?? drawn;

/// The text one sign at a time.
List<String> signsOf(String text) => [for (final r in text.runes) String.fromCharCode(r)];

final _marks = RegExp('[\u064b-\u065f\u0670\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufe0e\ufe0f\ufeff]');
const _tatweel = 'ـ';
bool _joinsNext(String? c) => c == _tatweel || _forms[c]?.$2 == 4;
bool _joinsBefore(String? c) => c == _tatweel || (_forms[c]?.$2 ?? 0) > 1;

/// The text with each letter in the form its place in the word asks for; vowel marks, which would
/// need placing one by one, are left out.
String joinLetters(String text) {
  final letters = signsOf(text.replaceAll(_marks, ''));
  String? at(int i) => i >= 0 && i < letters.length ? letters[i] : null;
  final out = StringBuffer();
  for (var i = 0; i < letters.length; i++) {
    final c = letters[i];
    final before = _joinsNext(at(i - 1)) && _joinsBefore(c);
    final alef = c == 'ل' ? _lamAlef[at(i + 1)] : null;
    if (alef != null) {
      out.writeCharCode(alef + (before ? 1 : 0));
      i++;
      continue;
    }
    final form = _forms[c];
    if (form == null) {
      out.write(c);
      continue;
    }
    final after = form.$2 == 4 && _joinsBefore(at(i + 1));
    out.writeCharCode(form.$1 + (before ? (after ? 3 : 1) : (after ? 2 : 0)));
  }
  return out.toString();
}

/// Left, right, European and Arabic number, the signs that can belong to a number, and everything neutral.
enum _Kind { l, r, en, an, es, cs, et, n }

final _letter = RegExp(r'\p{L}', unicode: true);
_Kind _kindOf(String c) {
  final n = c.runes.first;
  if ((n >= 0x660 && n <= 0x669) || n == 0x66b || n == 0x66c) return _Kind.an;
  if ((n >= 0x590 && n <= 0x8ff) || (n >= 0xfb1d && n <= 0xfdff) || (n >= 0xfe70 && n <= 0xfefc)) {
    return n == 0x60c ? _Kind.cs : (n == 0x61b ? _Kind.n : _Kind.r);
  }
  if (n >= 0x30 && n <= 0x39) return _Kind.en;
  if (c == '+' || c == '-') return _Kind.es;
  if (c == ':' || c == ',' || c == '.' || c == '/') return _Kind.cs;
  if (c == '%' || c == '#' || c == r'$' || c == '°' || c == '±') return _Kind.et;
  return _letter.hasMatch(c) ? _Kind.l : _Kind.n;
}

const _mirror = {
  '(': ')', ')': '(', '[': ']', ']': '[', '{': '}', '}': '{', '<': '>', '>': '<', '«': '»', '»': '«',
};

/// The way a text runs: by its first letter; numbers and signs alone go with the page.
bool runsRtl(String text, {required bool page}) {
  for (final c in signsOf(text)) {
    final kind = _kindOf(c);
    if (kind == _Kind.r || kind == _Kind.l) return kind == _Kind.r;
  }
  return page;
}

/// One line in the order it is seen from left to right (the Unicode rules for mixed text,
/// without embedded overrides).
String seenOrder(String line, {required bool rtl}) {
  final chars = signsOf(line);
  final kinds = [for (final c in chars) _kindOf(c)];
  final n = chars.length;
  final own = rtl ? _Kind.r : _Kind.l;
  _Kind? at(int i) => i >= 0 && i < n ? kinds[i] : null;
  // A sign between two digits belongs to the number; one beside a number belongs to it too.
  for (var i = 1; i < n - 1; i++) {
    final k = kinds[i];
    if ((k == _Kind.es || k == _Kind.cs) && kinds[i - 1] == _Kind.en && kinds[i + 1] == _Kind.en) kinds[i] = _Kind.en;
    if (k == _Kind.cs && kinds[i - 1] == _Kind.an && kinds[i + 1] == _Kind.an) kinds[i] = _Kind.an;
  }
  for (var i = 0; i < n; i++) {
    if (kinds[i] == _Kind.et && (at(i - 1) == _Kind.en || at(i + 1) == _Kind.en)) kinds[i] = _Kind.en;
  }
  // A number after Latin letters is part of them: DR01-012.
  var strong = own;
  for (var i = 0; i < n; i++) {
    final k = kinds[i];
    if (k == _Kind.es || k == _Kind.cs || k == _Kind.et) kinds[i] = _Kind.n;
    if (k == _Kind.l || k == _Kind.r) {
      strong = k;
    } else if (k == _Kind.en && strong == _Kind.l) {
      kinds[i] = _Kind.l;
    }
  }
  // Numbers count as Arabic from here on.
  _Kind side(_Kind? k) => k == null ? own : (k == _Kind.l ? _Kind.l : _Kind.r);
  // The two brackets of a pair go together: with the line when something inside runs its way,
  // otherwise with what stands before them.
  final waiting = <(String, int)>[];
  final pairs = <(int, int)>[];
  for (var i = 0; i < n; i++) {
    if (kinds[i] != _Kind.n) continue;
    final c = chars[i];
    if ('([{'.contains(c)) {
      waiting.add((_mirror[c]!, i));
    } else if (')]}'.contains(c)) {
      final open = waiting.lastIndexWhere((w) => w.$1 == c);
      if (open < 0) continue;
      pairs.add((waiting[open].$2, i));
      waiting.length = open;
    }
  }
  pairs.sort((a, b) => a.$1.compareTo(b.$1));
  for (final (from, to) in pairs) {
    final inside = [for (final k in kinds.sublist(from + 1, to)) if (k != _Kind.n) side(k)];
    if (inside.isEmpty) continue;
    final before = side(kinds.sublist(0, from).where((k) => k != _Kind.n).lastOrNull);
    kinds[from] = kinds[to] = inside.contains(own) ? own : before;
  }
  // Signs and spaces go with what is on both sides of them, otherwise with the line.
  for (var i = 0; i < n; i++) {
    if (kinds[i] != _Kind.n) continue;
    var end = i;
    while (at(end) == _Kind.n) {
      end++;
    }
    final a = side(at(i - 1)), b = side(at(end));
    for (; i < end; i++) {
      kinds[i] = a == b ? a : own;
    }
    i--;
  }
  final levels = [for (final k in kinds) k == _Kind.r ? 1 : (k == _Kind.l ? (rtl ? 2 : 0) : 2)];
  final order = [for (var i = 0; i < n; i++) i];
  for (var level = 2; level >= 1; level--) {
    for (var i = 0; i < n; i++) {
      if (levels[i] < level) continue;
      var end = i;
      while (end < n && levels[end] >= level) {
        end++;
      }
      order.setRange(i, end, order.sublist(i, end).reversed.toList());
      i = end;
    }
  }
  return [for (final i in order) levels[i].isOdd ? _mirror[chars[i]] ?? chars[i] : chars[i]].join();
}
