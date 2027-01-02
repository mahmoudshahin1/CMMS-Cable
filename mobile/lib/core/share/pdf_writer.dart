import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'arabic_text.dart';

/// A small PDF writer for the reports: text, tables and page numbers, in Arabic or English, with
/// the app's own font inside the file. It draws by the same rules as the web's `pdf.ts`; one test
/// file (web/src/lib/__tests__/fixtures/pdf_pages.json) holds both to the same pages.

/// As JavaScript rounds: a half goes up, also below zero.
double _rounded(double x) => (x + 0.5).floorToDouble();

/// What of a TrueType font the file needs: which glyph a letter has, and how wide it is.
class PdfFont {
  final Uint8List bytes;
  final ByteData _view;
  final Map<String, int> _tables = {};
  final Map<int, int> _glyphs = {};
  late final int unitsPerEm = _view.getUint16(_tables['head']! + 18);
  late final List<int> box = [for (final o in const [36, 38, 40, 42]) _scale(_view.getInt16(_tables['head']! + o))];
  late final int ascent = _scale(_view.getInt16(_tables['hhea']! + 4));
  late final int descent = _scale(_view.getInt16(_tables['hhea']! + 6));
  late final int _metrics = _view.getUint16(_tables['hhea']! + 34);

  /// The glyphs that were drawn, each with the text it stands for.
  final Map<int, String> used = {};

  PdfFont(this.bytes) : _view = ByteData.sublistView(bytes) {
    for (var i = 0; i < _view.getUint16(4); i++) {
      final at = 12 + i * 16;
      _tables[latin1.decode(bytes.sublist(at, at + 4))] = _view.getUint32(at + 8);
    }
    _readLetters(_tables['cmap']!);
  }

  int _scale(int units) => _rounded(units * 1000 / unitsPerEm).toInt();

  void _readLetters(int cmap) {
    final v = _view;
    for (var i = 0; i < v.getUint16(cmap + 2); i++) {
      final at = cmap + v.getUint32(cmap + 8 + i * 8);
      if (v.getUint16(at) == 4) {
        final segments = v.getUint16(at + 6) ~/ 2;
        final ends = at + 14, starts = at + 16 + segments * 2;
        for (var s = 0; s < segments; s++) {
          final end = v.getUint16(ends + s * 2), start = v.getUint16(starts + s * 2);
          final delta = v.getUint16(starts + segments * 2 + s * 2), offsetAt = starts + segments * 4 + s * 2;
          final offset = v.getUint16(offsetAt);
          for (var c = start; c <= end && c < 0xffff; c++) {
            final raw = offset == 0 ? c : v.getUint16(offsetAt + offset + (c - start) * 2);
            if (offset == 0 || raw != 0) _glyphs[c] = (raw + delta) & 0xffff;
          }
        }
      } else if (v.getUint16(at) == 12) {
        for (var g = 0; g < v.getUint32(at + 12); g++) {
          final from = at + 16 + g * 12, first = v.getUint32(from);
          for (var c = first; c <= v.getUint32(from + 4); c++) {
            _glyphs[c] = v.getUint32(from + 8) + c - first;
          }
        }
      }
    }
  }

  /// The glyph of a letter. A form the font does not have is drawn as the letter it was made from,
  /// and a sign it does not know as a question mark.
  int glyph(String c) => _own(c) ?? _glyphs[0x3f] ?? 0;
  int? _own(String c) => _glyphs[c.runes.first] ?? _glyphs[writtenAs(c).runes.first];

  int widthOf(int glyph) => _scale(_view.getUint16(_tables['hmtx']! + math.min(glyph, _metrics - 1) * 4));

  /// Width of joined text, in thousandths of its size.
  int measure(String joined) {
    var width = 0;
    for (final c in signsOf(joined)) {
      width += widthOf(glyph(c));
    }
    return width;
  }

  /// The glyph numbers of a line in the order it is seen, as the file writes them.
  String encode(String seen) {
    final hex = StringBuffer();
    for (final c in signsOf(seen)) {
      final id = glyph(c);
      used.putIfAbsent(id, () => _own(c) == null ? '?' : writtenAs(c));
      hex.write(id.toRadixString(16).padLeft(4, '0'));
    }
    return hex.toString();
  }
}

typedef PdfFonts = ({PdfFont regular, PdfFont bold});

/// Signs the font does not have, in letters that say the same.
const _signs = {
  'Ω': 'ohm', '\u2126': 'ohm', 'μ': 'µ', '→': '-', '←': '-', '↔': '-', '⇒': '-', '✓': '+', '✔': '+', '\u00a0': ' ', '\t': ' ',
};
final _unknown = RegExp('[Ω\u2126μ→←↔⇒✓✔\u00a0\t]');
String _drawable(String text) => text.replaceAllMapped(_unknown, (m) => _signs[m[0]] ?? m[0]!);

final _space = RegExp(r'\s+');
final _newLine = RegExp(r'\r?\n');

/// The words of a text on lines no wider than [width]; a word that is too long by itself is cut.
List<String> wrapText(String text, PdfFont font, double size, double width) {
  final room = width * 1000 / size;
  final lines = <String>[];
  for (final part in text.split(_newLine)) {
    var line = '';
    for (var word in part.split(_space).where((w) => w.isNotEmpty)) {
      if (line.isNotEmpty && font.measure(joinLetters('$line $word')) <= room) {
        line += ' $word';
        continue;
      }
      if (line.isNotEmpty) lines.add(line);
      var letters = signsOf(word);
      while (letters.length > 1 && font.measure(joinLetters(word)) > room) {
        var n = letters.length - 1;
        while (n > 1 && font.measure(joinLetters(letters.take(n).join())) > room) {
          n--;
        }
        lines.add(letters.take(n).join());
        letters = letters.sublist(n);
        word = letters.join();
      }
      line = word;
    }
    lines.add(line);
  }
  while (lines.length > 1 && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines;
}

/// [width]: its share of the table. Figures stand in the middle of their column.
typedef PdfColumn = ({String title, double width, bool figure});

sealed class PdfBlock {
  const PdfBlock();
}

class PdfTitle extends PdfBlock {
  final String text;
  final String sub;
  const PdfTitle(this.text, this.sub);
}

class PdfFacts extends PdfBlock {
  final List<(String, String)> rows;
  const PdfFacts(this.rows);
}

class PdfNote extends PdfBlock {
  final String text;
  const PdfNote(this.text);
}

class PdfHeading extends PdfBlock {
  final String text;
  final String aside;
  final String color;
  const PdfHeading(this.text, {this.aside = '', this.color = '0C4595'});
}

class PdfTable extends PdfBlock {
  final List<PdfColumn> columns;
  final List<List<String>> rows;

  /// The last line is the sum of the others.
  final bool total;

  /// How much of the page's width it takes.
  final double share;
  const PdfTable({required this.columns, required this.rows, this.total = false, this.share = 1});
}

/// [page]: the words at the foot, with {n} and {of} in them.
typedef PdfInput = ({List<PdfBlock> blocks, bool rtl, String title, String foot, String page});

Uint8List makePdf(PdfInput input, PdfFonts fonts) => _assemble(drawPages(input, fonts), fonts, input.title, input.rtl);

const double _width = 841.89, _height = 595.28, _margin = 30, _foot = 24;
const _navy = '082957', _ink = '1e293b', _grey = '64748b', _line = 'cbd5e1', _stripe = 'f4f7fb';

/// At most two decimals, and none that say nothing.
String _num(double x) {
  final text = (_rounded(x * 100) / 100).toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

String _paint(String hex) =>
    [for (final i in const [0, 2, 4]) _num(int.parse(hex.substring(i, i + 2), radix: 16) / 255)].join(' ');

enum _Align { start, middle, end }

/// A4 pages on their side: the blocks one under the other, tables carried on with their headings,
/// and the page number at the foot.
List<String> drawPages(PdfInput input, PdfFonts fonts) {
  final rtl = input.rtl;
  final pages = <List<String>>[[]];
  var out = pages.last;
  var y = _height - _margin;
  const bottom = _margin + _foot;
  const full = _width - 2 * _margin;
  void turn() {
    pages.add(out = []);
    y = _height - _margin;
  }

  void rect(double x, double top, double w, double h, String color) => out
      .add('${_paint(color)} rg ${_num(rtl ? _width - x - w : x)} ${_num(top - h)} ${_num(w)} ${_num(h)} re f');

  /// One line of text; [x] is measured from the side where the page begins to be read.
  void write(String raw, double x, double baseline, double width,
      {bool bold = false, required double size, required String color, _Align align = _Align.start, bool? runs}) {
    if (raw.isEmpty) return;
    final text = _drawable(raw);
    final font = bold ? fonts.bold : fonts.regular;
    final joined = joinLetters(text);
    final wide = font.measure(joined) * size / 1000;
    final at = switch (align) {
      _Align.start => x,
      _Align.end => x + width - wide,
      _Align.middle => x + (width - wide) / 2,
    };
    out.add('BT /${bold ? 'B' : 'R'} ${_num(size)} Tf ${_paint(color)} rg ${_num(rtl ? _width - at - wide : at)} '
        '${_num(baseline)} Td <${font.encode(seenOrder(joined, rtl: runs ?? runsRtl(raw, page: rtl)))}> Tj ET');
  }

  List<String> lines(String text, double width, {bool bold = false, required double size}) =>
      wrapText(_drawable(text), bold ? fonts.bold : fonts.regular, size, width);

  void table(PdfTable b) {
    const size = 7.8, leading = 11.5, pad = 4.0;
    final wide = full * b.share;
    final sum = b.columns.fold(0.0, (n, c) => n + c.width);
    final widths = [for (final c in b.columns) c.width / sum * wide];
    final starts = <double>[];
    for (var i = 0; i < widths.length; i++) {
      starts.add(_margin + widths.take(i).fold(0.0, (n, w) => n + w));
    }
    void line(List<List<String>> cells, double top, {required bool bold, required String color, int from = 0, int count = 99}) {
      for (final (i, cell) in cells.indexed) {
        // Every line of a cell runs the way the cell does, also one that begins with a word of the other language.
        final runs = runsRtl(cell.join(' '), page: rtl);
        for (final (n, text) in cell.skip(from).take(count).indexed) {
          write(text, starts[i] + pad, top - pad - 7.5 - n * leading, widths[i] - 2 * pad,
              bold: bold, size: size, color: color, align: b.columns[i].figure ? _Align.middle : _Align.start, runs: runs);
        }
      }
    }

    double heightOf(int n) => n * leading + 2 * pad - 1;
    int most(List<List<String>> cells) => cells.fold(0, (n, c) => math.max(n, c.length));
    final head = [for (final (i, c) in b.columns.indexed) lines(c.title, widths[i] - 2 * pad, bold: true, size: size)];
    final headHeight = most(head) * leading + 2 * pad - 1;
    void drawHead() {
      rect(_margin, y, wide, headHeight, _navy);
      line(head, y, bold: true, color: 'ffffff');
      y -= headHeight;
    }

    final rowLines = [
      for (final (r, row) in b.rows.indexed)
        [for (final (i, cell) in row.indexed) lines(cell, widths[i] - 2 * pad, bold: b.total && r == b.rows.length - 1, size: size)],
    ];
    final first = rowLines.isEmpty ? 0.0 : heightOf(math.min(4, most(rowLines.first)));
    if (y - headHeight - first < bottom) turn();
    drawHead();
    for (final (r, cells) in rowLines.indexed) {
      final bold = b.total && r == b.rows.length - 1;
      var left = math.max(1, most(cells));
      for (var from = 0; left > 0;) {
        final fits = ((y - bottom - 2 * pad + 1) / leading).floor();
        // A line that does not fit goes to the next page whole; only one longer than half a page is divided.
        if (fits < left && (left <= 18 || fits < 4) && y < _height - _margin - headHeight - 1) {
          turn();
          drawHead();
          continue;
        }
        final count = math.max(1, math.min(left, fits));
        final h = heightOf(count);
        if (bold || r.isOdd) rect(_margin, y, wide, h, bold ? 'e6edf8' : _stripe);
        line(cells, y, bold: bold, color: _ink, from: from, count: count);
        y -= h;
        rect(_margin, y + 0.4, wide, 0.4, _line);
        from += count;
        left -= count;
        if (left > 0) {
          turn();
          drawHead();
        }
      }
    }
    y -= 14;
  }

  for (final (i, b) in input.blocks.indexed) {
    switch (b) {
      case PdfTitle(:final text, :final sub):
        rect(0, _height, _width, 58, _navy);
        rect(0, _height - 58, _width, 3, 'F04E37');
        write(text, _margin, _height - 28, full, bold: true, size: 17, color: 'ffffff');
        write(sub, _margin, _height - 46, full, size: 10, color: 'dbe5f5');
        y = _height - 78;
      case PdfFacts(:final rows):
        for (final (title, value) in rows) {
          final text = lines(value, full - 170, size: 9.5);
          if (y - text.length * 14 < bottom) turn();
          write(title, _margin, y - 9, 160, bold: true, size: 9.5, color: _navy);
          for (final (n, t) in text.indexed) {
            write(t, _margin + 170, y - 9 - n * 14, full - 170, size: 9.5, color: _ink);
          }
          y -= text.length * 14 + 2;
        }
        y -= 8;
      case PdfNote():
        final text = lines(b.text, full, size: 8.5);
        if (y - text.length * 12.5 < bottom) turn();
        for (final (n, t) in text.indexed) {
          write(t, _margin, y - 8 - n * 12.5, full, size: 8.5, color: _grey);
        }
        y -= text.length * 12.5 + 6;
      case PdfHeading(:final text, :final aside, :final color):
        // A heading stays with what it is for.
        final next = i + 1 < input.blocks.length ? input.blocks[i + 1] : null;
        if (y - 26 - (next is PdfTable ? 60 : (next is PdfNote ? 80 : 14)) < bottom) turn();
        rect(_margin, y, 4, 17, color);
        write(text, _margin + 11, y - 13, full - 240, bold: true, size: 12.5, color: _navy);
        write(aside, _margin + full - 230, y - 12.5, 230, size: 9.5, color: _grey, align: _Align.end);
        y -= 25;
      case PdfTable():
        table(b);
    }
  }
  for (final (i, page) in pages.indexed) {
    out = page;
    rect(_margin, _margin + 13, full, 0.5, _line);
    write(input.foot, _margin, _margin, full - 120, size: 8, color: _grey);
    write(input.page.replaceFirst('{n}', '${i + 1}').replaceFirst('{of}', '${pages.length}'), _margin + full - 120, _margin, 120,
        size: 8, color: _grey, align: _Align.end);
  }
  return [for (final p in pages) p.join('\n')];
}

String _utf16(String text) => [for (final c in text.codeUnits) c.toRadixString(16).padLeft(4, '0')].join();

Uint8List _assemble(List<String> pages, PdfFonts fonts, String title, bool rtl) {
  final objects = <Uint8List>[];
  void add(String text) => objects.add(latin1.encode(text));
  void addStream(List<int> data, [String extra = '']) {
    final packed = zlib.encode(data);
    objects.add((BytesBuilder(copy: false)
          ..add(latin1.encode('<< /Length ${packed.length} /Filter /FlateDecode$extra >>\nstream\n'))
          ..add(packed)
          ..add(latin1.encode('\nendstream')))
        .takeBytes());
  }

  // 1 catalog, 2 page tree, 3 information, then five for each of the two fonts, then two for each page.
  const firstPage = 14;
  add('<< /Type /Catalog /Pages 2 0 R /ViewerPreferences << /DisplayDocTitle true${rtl ? ' /Direction /R2L' : ''} >> >>');
  add('<< /Type /Pages /Count ${pages.length} /Kids [${[for (var i = 0; i < pages.length; i++) '${firstPage + i * 2} 0 R'].join(' ')}] >>');
  add('<< /Title <feff${_utf16(title)}> >>');
  for (final (n, font) in [fonts.regular, fonts.bold].indexed) {
    final at = 4 + n * 5;
    final name = n == 1 ? 'AAAAAB+Cairo-Bold' : 'AAAAAA+Cairo-Regular';
    final glyphs = font.used.keys.toList()..sort();
    add('<< /Type /Font /Subtype /Type0 /BaseFont /$name /Encoding /Identity-H /DescendantFonts [${at + 1} 0 R] /ToUnicode ${at + 4} 0 R >>');
    add('<< /Type /Font /Subtype /CIDFontType2 /BaseFont /$name /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> '
        '/FontDescriptor ${at + 2} 0 R /CIDToGIDMap /Identity /DW 500 /W [${[for (final g in glyphs) '$g [${font.widthOf(g)}]'].join(' ')}] >>');
    add('<< /Type /FontDescriptor /FontName /$name /Flags 4 /FontBBox [${font.box.join(' ')}] /ItalicAngle 0 /Ascent ${font.ascent} '
        '/Descent ${font.descent} /CapHeight ${font.ascent} /StemV ${n == 1 ? 120 : 80} /FontFile2 ${at + 3} 0 R >>');
    addStream(font.bytes, ' /Length1 ${font.bytes.length}');
    final map = <String>[];
    for (var i = 0; i < glyphs.length; i += 100) {
      final some = glyphs.skip(i).take(100);
      map.addAll([
        '${some.length} beginbfchar',
        for (final g in some) '<${g.toRadixString(16).padLeft(4, '0')}> <${_utf16(font.used[g]!)}>',
        'endbfchar',
      ]);
    }
    addStream(latin1.encode([
      '/CIDInit /ProcSet findresource begin 12 dict begin begincmap',
      '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def /CMapName /Adobe-Identity-UCS def /CMapType 2 def',
      '1 begincodespacerange <0000> <ffff> endcodespacerange',
      ...map,
      'endcmap CMapName currentdict /CMap defineresource pop end end',
    ].join('\n')));
  }
  for (final (i, page) in pages.indexed) {
    add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $_width $_height] /Resources << /Font << /R 4 0 R /B 9 0 R >> >> '
        '/Contents ${firstPage + i * 2 + 1} 0 R >>');
    addStream(latin1.encode(page));
  }

  final file = BytesBuilder(copy: false)
    ..add(latin1.encode('%PDF-1.7\n%'))
    ..add(const [0xe2, 0xe3, 0xcf, 0xd3, 0x0a]);
  final offsets = <int>[];
  for (final (i, object) in objects.indexed) {
    offsets.add(file.length);
    file
      ..add(latin1.encode('${i + 1} 0 obj\n'))
      ..add(object)
      ..add(latin1.encode('\nendobj\n'));
  }
  final xref = file.length;
  file.add(latin1.encode('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n'
      '${[for (final o in offsets) '${'$o'.padLeft(10, '0')} 00000 n \n'].join()}'
      'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R /Info 3 0 R >>\nstartxref\n$xref\n%%EOF\n'));
  return file.takeBytes();
}
