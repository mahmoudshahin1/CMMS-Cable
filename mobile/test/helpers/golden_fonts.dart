import 'dart:io';

import 'package:flutter/services.dart';

/// Loads bundled Inter + Cairo fonts and the Flutter SDK's MaterialIcons font
/// so golden tests render real typography and icon glyphs instead of Ahem boxes.
Future<void> loadGoldenFonts() async {
  Future<void> loadFamily(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final path in files) {
      final file = File(path);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
    }
    await loader.load();
  }

  await loadFamily('Inter', [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
    'assets/fonts/Inter-Bold.ttf',
  ]);
  await loadFamily('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
    'assets/fonts/Cairo-ExtraBold.ttf',
  ]);

  final iconFontPath = _resolveMaterialIconsFontPath();
  if (iconFontPath != null) {
    final bytes = await File(iconFontPath).readAsBytes();
    final loader = FontLoader('MaterialIcons');
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

String? _resolveMaterialIconsFontPath() {
  const rel = 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final candidates = <String>[];

  final envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add('$envRoot/$rel');
  }

  // Platform.resolvedExecutable under `flutter test` is typically
  // `<flutter_root>/bin/cache/dart-sdk/bin/dart(.exe)` or `flutter_tester`.
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6; i++) {
    final candidate = '${dir.path}/$rel';
    candidates.add(candidate);
    if (dir.parent.path == dir.path) break;
    dir = dir.parent;
  }

  candidates.add('C:/src/flutter/$rel');

  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}
