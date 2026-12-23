import 'package:flutter/services.dart';

/// Turns Arabic and Persian digits, and the Arabic decimal mark, into the ones
/// the server and `num.parse` understand.
String normalizeDigits(String input) {
  final out = StringBuffer();
  for (final rune in input.runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      out.write(rune - 0x0660);
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      out.write(rune - 0x06F0);
    } else if (rune == 0x066B) {
      out.write('.');
    } else if (rune != 0x066C) {
      out.writeCharCode(rune);
    }
  }
  return out.toString().trim();
}

/// What the employee code box keeps of what is typed: digits, four at most, Arabic ones too.
class CodeDigitsFormatter extends TextInputFormatter {
  const CodeDigitsFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = normalizeDigits(newValue.text).replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 4) digits = digits.substring(0, 4);
    return TextEditingValue(text: digits, selection: TextSelection.collapsed(offset: digits.length));
  }
}
