class SupportConfig {
  SupportConfig._();

  static const String adminEmailFallback = 'mahmoud.mohamed@energyacables.com';
}

/// Builds a mailto URI addressed to the CMMS system administrator.
Uri buildAdminMailto(String email, {String? userName, String? note}) {
  final subject = Uri.encodeComponent('CMMS - طلب دعم');
  final bodyText = (note != null && note.trim().isNotEmpty)
      ? 'السلام عليكم،\n\n${note.trim()}\n'
      : (userName != null && userName.trim().isNotEmpty)
      ? 'مرحباً،\nأنا ${userName.trim()} وأحتاج إلى مساعدة في نظام CMMS.\n'
      : 'مرحباً،\nأحتاج إلى مساعدة في نظام CMMS.\n';
  final body = Uri.encodeComponent(bodyText);
  return Uri.parse('mailto:${email.trim()}?subject=$subject&body=$body');
}
