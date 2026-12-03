import 'dart:ui' show TextDirection;

import 'package:intl/intl.dart' as intl;

/// Detects the natural reading direction of user-authored text so mixed
/// Arabic/English strings (like `"DR01 ثم عربي"`) render cleanly regardless of
/// the surrounding app UI locale.
TextDirection textDirectionFor(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return TextDirection.ltr;
  return intl.Bidi.detectRtlDirectionality(trimmed)
      ? TextDirection.rtl
      : TextDirection.ltr;
}
