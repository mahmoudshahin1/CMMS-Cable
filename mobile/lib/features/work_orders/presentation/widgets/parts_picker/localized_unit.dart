import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';

/// Maps a catalog unit code (`piece`, `liter`, `meter`, `kg`, `set`) to its
/// localized label. Unknown units are returned as-is.
String localizedUnit(BuildContext context, String unit) {
  switch (unit.trim().toLowerCase()) {
    case 'piece':
      return context.tr('unit_piece');
    case 'liter':
      return context.tr('unit_liter');
    case 'meter':
      return context.tr('unit_meter');
    case 'kg':
      return context.tr('unit_kg');
    case 'set':
      return context.tr('unit_set');
    default:
      return unit;
  }
}
