import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/share/arabic_text.dart';
import 'package:orning_and_evening_remembrances/core/share/pdf_writer.dart';

PdfFonts _fonts() => (
      regular: PdfFont(File('assets/fonts/Cairo-Regular.ttf').readAsBytesSync()),
      bold: PdfFont(File('assets/fonts/Cairo-Bold.ttf').readAsBytesSync()),
    );

PdfBlock _block(Map<String, dynamic> b) => switch (b['type']) {
      'title' => PdfTitle(b['text'] as String, b['sub'] as String),
      'facts' => PdfFacts([for (final r in b['rows'] as List) ((r as List)[0] as String, r[1] as String)]),
      'note' => PdfNote(b['text'] as String),
      'heading' => PdfHeading(b['text'] as String, aside: b['aside'] as String? ?? '', color: b['color'] as String? ?? '0C4595'),
      _ => PdfTable(
          columns: [
            for (final c in b['columns'] as List)
              (title: (c as Map)['title'] as String, width: (c['width'] as num).toDouble(), figure: c['figure'] == true),
          ],
          rows: [for (final r in b['rows'] as List) (r as List).cast<String>()],
          total: b['total'] == true,
          share: (b['share'] as num?)?.toDouble() ?? 1,
        ),
    };

PdfInput _input(Map<String, dynamic> j) => (
      blocks: [for (final b in j['blocks'] as List) _block(Map<String, dynamic>.from(b as Map))],
      rtl: j['rtl'] as bool, title: 'تقرير', foot: j['foot'] as String, page: j['page'] as String,
    );

void main() {
  // The pages the web draws, line by line: they were looked at as pictures, and the phone's have to be the same.
  final fixture = (jsonDecode(File('../web/src/lib/__tests__/fixtures/pdf_pages.json').readAsStringSync()) as List)
      .map((j) => Map<String, dynamic>.from(j as Map))
      .toList();

  test('draws the same pages as the web', () {
    for (final j in fixture) {
      final pages = drawPages(_input(j), _fonts());
      final wanted = [for (final p in j['pages'] as List) (p as List).cast<String>()];
      expect(pages.length, wanted.length);
      for (final (i, page) in pages.indexed) {
        expect(page.split('\n'), wanted[i], reason: 'page ${i + 1}');
      }
    }
  });

  test('the file is whole: every object where the index says, every page readable', () {
    final Uint8List bytes = makePdf(_input(fixture.first), _fonts());
    final text = latin1.decode(bytes);
    expect(text, startsWith('%PDF-1.7'));
    final xref = int.parse(RegExp(r'startxref\n(\d+)\n%%EOF\n$').firstMatch(text)![1]!);
    final offsets = [for (final m in RegExp(r'(\d{10}) 00000 n').allMatches(text.substring(xref))) int.parse(m[1]!)];
    for (final (i, at) in offsets.indexed) {
      expect(text.startsWith('${i + 1} 0 obj', at), isTrue, reason: 'object ${i + 1}');
    }
    final streams = [
      for (final m in RegExp(r'/Length (\d+) /Filter /FlateDecode[^\n]*\nstream\n').allMatches(text))
        zlib.decode(bytes.sublist(m.end, m.end + int.parse(m[1]!))),
    ];
    expect(streams.first.length, File('assets/fonts/Cairo-Regular.ttf').lengthSync());
    expect(latin1.decode(streams.last), contains(' Tj ET'));
  });

  test('joins Arabic letters and puts a mixed line in the order it is seen', () {
    expect(joinLetters('بيت').runes, [0xfe91, 0xfef4, 0xfe96]);
    expect(joinLetters('لا').runes, [0xfefb]);
    expect(signsOf(joinLetters('الإصلاح لأنه')).map(writtenAs).join(), 'الإصلاح لأنه');
    expect(seenOrder('كود DR01-012 (جديد)', rtl: true), '(ديدج) DR01-012 دوك');
    expect(seenOrder('ضغط ٦.٥ بار', rtl: true), 'راب ٦.٥ طغض');
    expect(seenOrder('Motor (محرك) 5.5 kW', rtl: false), 'Motor (كرحم) 5.5 kW');
  });
}
