import 'dart:ui' show TextDirection;

import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/utils/bidi_text.dart';

void main() {
  test('textDirectionFor detects Arabic, English, and mixed code+Arabic text', () {
    expect(textDirectionFor('تلف رولمان بلي المحرك'), TextDirection.rtl);
    expect(textDirectionFor('Bearing replaced on DR01'), TextDirection.ltr);
    expect(textDirectionFor('DR01 ثم عربي'), TextDirection.rtl);
    expect(textDirectionFor(''), TextDirection.ltr);
  });
}
