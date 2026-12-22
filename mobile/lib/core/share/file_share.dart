import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Hands a file to the phone's share sheet (WhatsApp, mail, Drive…).
abstract final class FileShare {
  static const _channel = MethodChannel('cmms/share');

  static Future<void> share(Uint8List bytes, {required String name, required String type}) async {
    // Only the last file is kept: the other app reads it after we return.
    final folder = Directory('${(await getTemporaryDirectory()).path}/shared');
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final file = File('${folder.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await _channel.invokeMethod<void>('shareFile', {'path': file.path, 'type': type});
  }
}
