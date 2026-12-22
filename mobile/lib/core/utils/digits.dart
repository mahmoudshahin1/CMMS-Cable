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
