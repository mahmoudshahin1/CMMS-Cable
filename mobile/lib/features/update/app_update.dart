import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_download.dart';
import 'app_release.dart';

/// What Android does for an update (AppInstaller.kt).
class UpdatePhone {
  const UpdatePhone();
  static const _channel = MethodChannel('cmms/update');

  /// Other phones and computers only get the page to download from.
  bool get installs => Platform.isAndroid;
  Future<Directory> folder() async => Directory('${(await getTemporaryDirectory()).path}/updates');
  Future<int?> room() => _channel.invokeMethod<int>('room');
  Future<bool> allowed() async => await _channel.invokeMethod<bool>('allowed') ?? false;

  /// Opens the phone's page where the person allows this app to install.
  Future<void> allow() => _channel.invokeMethod<void>('allow');

  /// "ok", "broken", "older" or "other_key".
  Future<String> check(String path, String? sha256) async =>
      await _channel.invokeMethod<String>('check', {'path': path, 'sha256': sha256}) ?? 'broken';
  Future<void> install(String path) => _channel.invokeMethod<void>('install', {'path': path});
}

enum UpdateStep {
  /// A newer version is there, nothing started.
  offered,
  downloading,
  checking,

  /// The phone asks first whether this app may install.
  asking,

  /// Android's install screen was opened; it can be opened again.
  ready,
  failed,
}

/// The newer version, if there is one, and how far its installation is.
class AppUpdate extends ChangeNotifier {
  static final AppUpdate instance = AppUpdate();

  final Future<AppRelease?> Function() _check;
  final UpdatePhone phone;
  final http.Client Function() _client;
  final DateTime Function() _now;
  final Duration _pause;

  AppUpdate({
    Future<AppRelease?> Function() check = AppRelease.fetch,
    this.phone = const UpdatePhone(),
    http.Client Function() client = http.Client.new,
    DateTime Function() now = DateTime.now,
    Duration pause = const Duration(seconds: 3),
  })  : _check = check,
        _client = client,
        _now = now,
        _pause = pause;

  AppRelease? release;
  UpdateStep step = UpdateStep.offered;
  UpdateFailure? failure;
  int arrived = 0;
  int? total;
  File? _file;

  /// The file is on the phone already. Some phones close an app the moment it is
  /// allowed to install; opened again, it only has to be put in.
  bool downloaded = false;
  http.Client? _going;
  bool _stop = false;

  // A shared phone: one person's "Later" must not hide it from the next shift.
  static const Duration _putOff = Duration(hours: 8);
  DateTime? _hiddenUntil;

  bool get busy => step == UpdateStep.downloading || step == UpdateStep.checking;
  bool get visible {
    final until = _hiddenUntil;
    return release != null && (busy || until == null || !_now().isBefore(until));
  }

  void postpone() {
    _hiddenUntil = _now().add(_putOff);
    notifyListeners();
  }

  /// Asked for from the settings: shown again, also after "Later".
  void show() {
    _hiddenUntil = null;
    notifyListeners();
  }

  /// Asks the server. Throws when it is not reachable.
  Future<void> look() async {
    final found = await _check();
    // What is being put in now is finished first.
    if (busy) return;
    if (found?.build != release?.build || found?.sha256 != release?.sha256) {
      release = found;
      step = UpdateStep.offered;
      failure = null;
      _hiddenUntil = null;
      _file = null;
      downloaded = false;
      notifyListeners();
    }
    if (found == null) return _tidy();
    if (step == UpdateStep.offered && phone.installs) {
      final folder = await phone.folder();
      final there = arrivedApp(found, folder) != null;
      if (there != downloaded && release?.build == found.build && release?.sha256 == found.sha256 && !busy) {
        downloaded = there;
        notifyListeners();
      }
    }
  }

  /// The file of a version that is in now only takes room.
  Future<void> _tidy() async {
    try {
      if (!phone.installs) return;
      final folder = await phone.folder();
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    } catch (_) {}
  }

  Future<void> start() async {
    if (busy) return;
    if (step == UpdateStep.failed) {
      // The file on the server may have been changed since.
      try {
        await look();
      } catch (_) {}
    }
    final wanted = release;
    if (wanted == null || busy) return;
    _stop = false;
    failure = null;
    arrived = 0;
    total = wanted.size;
    _to(UpdateStep.downloading);
    try {
      final file = await _bring(wanted);
      _to(UpdateStep.checking);
      final verdict = await phone.check(file.path, wanted.sha256);
      if (verdict != 'ok') {
        downloaded = false;
        try {
          await file.delete();
        } catch (_) {}
        // "older": the file on the site is not the one it speaks of.
        throw UpdateFailure(switch (verdict) {
          'other_key' => UpdateProblem.otherKey,
          'older' => UpdateProblem.notThere,
          _ => UpdateProblem.broken,
        });
      }
      _file = file;
      await install();
    } on DownloadStopped {
      downloaded = false;
      _to(UpdateStep.offered);
    } on UpdateFailure catch (e) {
      failure = e;
      _to(UpdateStep.failed);
    } catch (_) {
      failure = const UpdateFailure(UpdateProblem.notOpened);
      _to(UpdateStep.failed);
    }
  }

  /// The Wi-Fi drops between the machines: it goes on by itself as long as something still arrives.
  Future<File> _bring(AppRelease wanted) async {
    final folder = await phone.folder();
    var tries = 0, reached = 0;
    while (true) {
      final client = _going = _client();
      try {
        return await downloadApp(
          wanted,
          folder: folder,
          client: client,
          room: phone.room,
          stopped: () => _stop,
          onProgress: _progress,
        );
      } on UpdateFailure catch (e) {
        if (_stop) throw const DownloadStopped();
        if (arrived > reached) tries = 0;
        reached = arrived;
        if (e.problem != UpdateProblem.dropped || ++tries >= 3) rethrow;
        await Future<void>.delayed(_pause);
        if (_stop) throw const DownloadStopped();
      } finally {
        client.close();
      }
    }
  }

  void _progress(int now, int? all) {
    final before = _percent(arrived, total), after = _percent(now, all);
    arrived = now;
    total = all;
    // A hundred steps are enough to draw.
    if (before != after) notifyListeners();
  }

  static int _percent(int part, int? whole) => whole == null || whole == 0 ? part >> 20 : part * 100 ~/ whole;

  void cancel() {
    if (step != UpdateStep.downloading) return;
    _stop = true;
    _going?.close();
  }

  /// Opens Android's install screen, or first the page where the phone allows it.
  Future<void> install() async {
    final file = _file;
    try {
      // The phone may have cleared it meanwhile.
      if (file == null || !await file.exists()) {
        _file = null;
        downloaded = false;
        _to(UpdateStep.offered);
        return;
      }
      if (!await phone.allowed()) {
        _to(UpdateStep.asking);
        return;
      }
      _to(UpdateStep.ready);
      await phone.install(file.path);
    } catch (_) {
      failure = const UpdateFailure(UpdateProblem.notOpened);
      _to(UpdateStep.failed);
    }
  }

  /// Opens the phone's page; [resumed] goes on when the person comes back.
  Future<void> allow() async {
    try {
      await phone.allow();
    } catch (_) {
      failure = const UpdateFailure(UpdateProblem.notOpened);
      _to(UpdateStep.failed);
    }
  }

  Future<void> resumed() async {
    if (step != UpdateStep.asking) return;
    try {
      if (await phone.allowed()) await install();
    } catch (_) {}
  }

  void _to(UpdateStep next) {
    step = next;
    notifyListeners();
  }
}
