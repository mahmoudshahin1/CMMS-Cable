import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'app_release.dart';

/// Why a new version could not be put in.
enum UpdateProblem { dropped, noRoom, notThere, broken, otherKey, notOpened }

class UpdateFailure implements Exception {
  final UpdateProblem problem;

  /// For [UpdateProblem.noRoom]: how much has to be free.
  final int? needed;
  const UpdateFailure(this.problem, {this.needed});

  @override
  String toString() => 'UpdateFailure(${problem.name})';
}

/// Stopped by the person; what has arrived stays for the next time.
class DownloadStopped implements Exception {
  const DownloadStopped();
}

String _name(AppRelease release) => 'cmms-${release.build}-${release.sha256?.substring(0, 12) ?? 'plain'}';

/// The file of [release] in [folder], once it has arrived whole.
File? arrivedApp(AppRelease release, Directory folder) {
  final file = File('${folder.path}/${_name(release)}.apk');
  return release.sha256 != null && file.existsSync() && file.lengthSync() == release.size ? file : null;
}

/// Brings the app file of [release] into [folder] and gives it back whole.
///
/// The factory's Wi-Fi drops: what has arrived stays on the phone, and the next
/// try goes on from there. That needs the file's fingerprint, or pieces of two
/// different files could be put together; without it every try starts anew.
Future<File> downloadApp(
  AppRelease release, {
  required Directory folder,
  required http.Client client,
  required void Function(int arrived, int? total) onProgress,
  required bool Function() stopped,
  Future<int?> Function()? room,
  Duration silence = const Duration(seconds: 30),
}) async {
  final done = File('${folder.path}/${_name(release)}.apk'), part = File('${folder.path}/${_name(release)}.part');
  try {
    await folder.create(recursive: true);
    await for (final old in folder.list()) {
      final name = old.path.split(RegExp(r'[/\\]')).last;
      if (name != '${_name(release)}.apk' && name != '${_name(release)}.part') await old.delete(recursive: true);
    }
    final whole = arrivedApp(release, folder);
    if (whole != null) return whole;
    if (await done.exists()) await done.delete();
    var have = await part.exists() ? await part.length() : 0;
    if (have > 0 && (release.sha256 == null || have > (release.size ?? 0))) {
      await part.delete();
      have = 0;
    }
    if (have > 0 && have == release.size) return await part.rename(done.path);

    final request = http.Request('GET', release.download)
      // As it is on the server: a packed answer has another length and no middle to go on from.
      ..headers['accept-encoding'] = 'identity';
    if (have > 0) request.headers['range'] = 'bytes=$have-';
    final answer = await client.send(request).timeout(const Duration(seconds: 15));
    if (answer.statusCode == 416) {
      await part.delete();
      throw const UpdateFailure(UpdateProblem.dropped);
    }
    // A missing file is answered with the site's own page.
    final kind = answer.headers['content-type'] ?? '';
    if (answer.statusCode != 200 && answer.statusCode != 206 || kind.startsWith('text/')) {
      throw UpdateFailure(answer.statusCode >= 500 ? UpdateProblem.dropped : UpdateProblem.notThere);
    }
    final goesOn = answer.statusCode == 206 &&
        (answer.headers['content-range'] ?? '').startsWith('bytes $have-');
    if (answer.statusCode == 206 && !goesOn) {
      await part.delete();
      throw const UpdateFailure(UpdateProblem.dropped);
    }
    if (!goesOn) have = 0;
    final length = answer.contentLength;
    final total = release.size ?? (length == null ? null : have + length);
    if (length != null && have + length != total) {
      // Another file than the one spoken of: the server was updated since. Asked again with the next press.
      if (await part.exists()) await part.delete();
      throw const UpdateFailure(UpdateProblem.notThere);
    }

    if (total != null && room != null) {
      // The rest of the file, and Android's own copy while it installs.
      final needed = total - have + total + (50 << 20);
      final free = await room();
      if (free != null && free < needed) throw UpdateFailure(UpdateProblem.noRoom, needed: needed);
    }

    final out = await part.open(mode: goesOn ? FileMode.append : FileMode.write);
    try {
      onProgress(have, total);
      await for (final piece in answer.stream.timeout(silence)) {
        if (stopped()) throw const DownloadStopped();
        await out.writeFrom(piece);
        have += piece.length;
        onProgress(have, total);
      }
      await out.flush();
    } finally {
      await out.close();
    }
    if (total != null && have != total) {
      if (have > total) await part.delete();
      throw UpdateFailure(have > total ? UpdateProblem.broken : UpdateProblem.dropped);
    }
    return await part.rename(done.path);
  } on FileSystemException catch (e) {
    throw UpdateFailure(e.osError?.errorCode == 28 ? UpdateProblem.noRoom : UpdateProblem.dropped);
  } on TimeoutException {
    throw const UpdateFailure(UpdateProblem.dropped);
  } on SocketException {
    throw const UpdateFailure(UpdateProblem.dropped);
  } on HttpException {
    throw const UpdateFailure(UpdateProblem.dropped);
  } on http.ClientException {
    throw const UpdateFailure(UpdateProblem.dropped);
  }
}
