import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;

import 'file_share.dart';

typedef ExcelSheet = ({String name, List<double> widths, List<List<Object?>> rows, int headerRow});

/// Writes [sheets] to an Excel file that reads right to left in Arabic.
Uint8List buildExcel(List<ExcelSheet> sheets, {required bool isArabic}) {
  final book = xl.Excel.createExcel();
  final firstSheet = book.getDefaultSheet()!;
  for (final s in sheets) {
    final sheet = book[s.name];
    for (final row in s.rows) {
      sheet.appendRow([
        for (final value in row)
          switch (value) {
            null => null,
            int v => xl.IntCellValue(v),
            double v => xl.DoubleCellValue(v),
            _ => xl.TextCellValue(value.toString()),
          },
      ]);
    }
    for (var c = 0; c < s.rows[s.headerRow].length; c++) {
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: s.headerRow)).cellStyle = xl.CellStyle(bold: true);
    }
    for (var c = 0; c < s.widths.length; c++) {
      sheet.setColumnWidth(c, s.widths[c]);
    }
  }
  book
    ..setDefaultSheet(sheets.first.name)
    ..delete(firstSheet)
    // The package forgets the direction of a new sheet the first time it is
    // written, so it is set on sheets that were written once already.
    ..encode();
  for (final sheet in book.sheets.values) {
    sheet.isRTL = isArabic;
  }
  return Uint8List.fromList(book.encode()!);
}

Future<void> shareExcel(Uint8List bytes, String name) =>
    FileShare.share(bytes, name: name, type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
