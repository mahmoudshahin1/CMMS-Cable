import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/localization/app_strings.dart';
import 'app_release.dart';

/// Lays a "there is a new version" card over [child] when the server offers one.
/// Android cannot be updated silently: the button downloads the file, and the
/// phone asks the person to install it.
class UpdateNotice extends StatefulWidget {
  final Widget child;
  final Future<AppRelease?> Function() check;
  final Future<bool> Function(Uri) open;
  final DateTime Function()? now;

  const UpdateNotice({
    super.key,
    required this.child,
    this.check = AppRelease.fetch,
    this.open = _openOutside,
    this.now,
  });

  static Future<bool> _openOutside(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  @override
  State<UpdateNotice> createState() => _UpdateNoticeState();
}

class _UpdateNoticeState extends State<UpdateNotice> with WidgetsBindingObserver {
  AppRelease? _release;
  // A shared phone: one person's "Later" must not hide it from the next shift.
  static const Duration _putOff = Duration(hours: 8);
  int? _later;
  DateTime? _laterUntil;
  bool _failed = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A shared phone may stay open for days.
    _timer = Timer.periodic(const Duration(hours: 1), (_) => _look());
    unawaited(_look());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    try {
      final release = await widget.check();
      if (mounted) setState(() => _release = release);
    } catch (_) {
      // Server not reachable: keep what was known.
    }
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  void _postpone(AppRelease release) => setState(() {
        _later = release.build;
        _laterUntil = _now().add(_putOff);
      });

  Future<void> _download(AppRelease release) async {
    var opened = false;
    try {
      opened = await widget.open(release.download);
    } catch (_) {}
    if (mounted) setState(() => _failed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final release = _release;
    final until = _laterUntil;
    final show = release != null &&
        !(release.build == _later && until != null && _now().isBefore(until));
    final isArabic = context.isArabic;
    final theme = Theme.of(context);
    // Always a Stack, so that showing the card never rebuilds the app under it.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (show)
          Positioned(
            left: 12,
            right: 12,
            top: 8,
            child: SafeArea(
              child: Material(
                key: const ValueKey('update-notice'),
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                color: theme.colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isArabic
                            ? 'فيه تحديث جديد للتطبيق ${release.version}'
                            : 'A new version ${release.version} is ready',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _failed
                            ? (isArabic
                                ? 'المتصفح ما فتحش. افتح العنوان ده: ${release.download}'
                                : 'The browser did not open. Go to: ${release.download}')
                            : (isArabic
                                ? 'اضغط تحديث، وبعد ما الملف ينزل افتحه ووافق على التثبيت.'
                                : 'Tap Update, then open the downloaded file and allow the install.'),
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => _postpone(release),
                            child: Text(isArabic ? 'بعدين' : 'Later'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => _download(release),
                            child: Text(isArabic ? 'تحديث' : 'Update'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
