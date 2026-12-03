/// Parses a scanned QR payload into a machine code.
///
/// Accepts:
/// - Canonical format: `CMMS:MACHINE:<code>` (case-insensitive prefix)
/// - Legacy bare machine code: e.g. `DR01`, `EX02`, `CCV-1` (2–20 alphanumeric,
///   hyphen, or underscore characters, containing at least one letter or digit).
///
/// Returns `null` for empty strings, URLs, or arbitrary garbage.
String? parseMachineQr(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  const prefix = 'cmms:machine:';
  final lower = trimmed.toLowerCase();
  if (lower.startsWith(prefix)) {
    final code = trimmed.substring(prefix.length).trim();
    if (code.isEmpty || !_validCode.hasMatch(code)) return null;
    return code;
  }

  // Reject URLs or multi-word / punctuated strings
  if (trimmed.contains('://') || trimmed.contains(' ') || trimmed.contains('/')) {
    return null;
  }
  if (_validCode.hasMatch(trimmed)) {
    return trimmed;
  }
  return null;
}

final RegExp _validCode = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{1,19}$');
