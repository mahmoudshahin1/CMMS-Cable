import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/localization/app_strings.dart';
import 'app_download.dart';
import 'app_update.dart';

/// Lays a "there is a new version" card over [child] when the server offers one.
/// The button brings the file inside the app and opens Android's install screen;
/// Android cannot be updated silently, so the person agrees there.
class UpdateNotice extends StatefulWidget {
  final Widget child;
  final AppUpdate? update;
  final Future<bool> Function(Uri) open;

  const UpdateNotice({super.key, required this.child, this.update, this.open = _openOutside});

  static Future<bool> _openOutside(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

  @override
  State<UpdateNotice> createState() => _UpdateNoticeState();
}

class _UpdateNoticeState extends State<UpdateNotice> with WidgetsBindingObserver {
  late final AppUpdate _update = widget.update ?? AppUpdate.instance;
  bool _noBrowser = false;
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
    if (state != AppLifecycleState.resumed) return;
    unawaited(_update.resumed());
    unawaited(_look());
  }

  Future<void> _look() async {
    try {
      await _update.look();
    } catch (_) {
      // Server not reachable: keep what was known.
    }
    // "Later" ends by itself, and nothing else may say so.
    if (mounted) setState(() {});
  }

  void _start() {
    _noBrowser = false;
    unawaited(_update.start());
  }

  Future<void> _browser() async {
    var opened = false;
    try {
      opened = await widget.open(_update.release!.download);
    } catch (_) {}
    if (mounted) setState(() => _noBrowser = !opened);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _update,
        // Always a Stack, so that showing the card never rebuilds the app under it.
        builder: (context, child) => Stack(
          fit: StackFit.passthrough,
          children: [
            child!,
            if (_update.visible) Positioned(left: 12, right: 12, top: 8, child: SafeArea(child: _card(context))),
          ],
        ),
        child: widget.child,
      );

  Widget _card(BuildContext context) {
    final theme = Theme.of(context);
    final ar = context.isArabic;
    String tx(String arabic, String english) => ar ? arabic : english;
    final release = _update.release!, step = _update.step;
    final later = TextButton(onPressed: _update.postpone, child: Text(tx('بعدين', 'Later')));
    Widget main(String label, VoidCallback onPressed) =>
        FilledButton(key: const ValueKey('update-go'), onPressed: onPressed, child: Text(label));

    final kept = tx('اللي لسه متبعتش محفوظ ومش هيضيع.', 'What is not sent yet is kept.');
    final (String title, String text, List<Widget> buttons) = switch (step) {
      UpdateStep.offered when _update.downloaded => (
          tx('النسخة ${release.version} نزلت وجاهزة للتثبيت', 'Version ${release.version} is here, ready to install'),
          tx('دوس ثبّت، ووافق في شاشة الموبايل، وبعدها دوس "فتح". $kept', 'Tap Install, agree on the phone\'s own screen, then tap "Open". $kept'),
          [later, main(tx('ثبّت', 'Install'), _start)],
        ),
      UpdateStep.offered => (
          tx('فيه تحديث جديد للتطبيق ${release.version}', 'A new version ${release.version} is ready'),
          _update.phone.installs
              ? tx('دوس تحديث: النسخة بتنزل هنا، وبعدها الموبايل بيسألك توافق على التثبيت. $kept',
                  'Tap Update: it is downloaded here, then the phone asks you to allow the install. $kept')
              : tx('اضغط تحديث، وبعد ما الملف ينزل افتحه ووافق على التثبيت.', 'Tap Update, then open the downloaded file and allow the install.'),
          [later, main(tx('تحديث', 'Update'), _update.phone.installs ? _start : _browser)],
        ),
      UpdateStep.downloading => (
          tx('بننزّل النسخة ${release.version}', 'Downloading ${release.version}'),
          _sizes(ar),
          [TextButton(onPressed: _update.cancel, child: Text(tx('وقّف', 'Stop')))],
        ),
      UpdateStep.checking => (
          tx('النسخة ${release.version} وصلت', 'Version ${release.version} has arrived'),
          tx('بنتأكد إن الملف وصل سليم...', 'Checking that the file arrived whole...'),
          const <Widget>[],
        ),
      UpdateStep.asking => (
          tx('الموبايل محتاج إذنك مرة واحدة', 'The phone needs your permission once'),
          tx('دوس "افتح الإعدادات"، وشغّل السماح للتطبيق ده بالتثبيت، وارجع هنا. التثبيت هيكمل لوحده، ولو التطبيق اتقفل افتحه تاني ودوس ثبّت.',
              'Tap "Open settings", allow this app to install, and come back. The install goes on by itself; if the app was closed, open it again and tap Install.'),
          [later, main(tx('افتح الإعدادات', 'Open settings'), _update.allow)],
        ),
      UpdateStep.ready => (
          tx('النسخة ${release.version} جاهزة للتثبيت', 'Version ${release.version} is ready to install'),
          tx('وافق على التثبيت في شاشة الموبايل، وبعدها دوس "فتح". $kept', 'Agree on the phone\'s own screen, then tap "Open". $kept'),
          [later, main(tx('ثبّت', 'Install'), _update.install)],
        ),
      UpdateStep.failed => (
          tx('التحديث لسه مكملش', 'The update is not finished'),
          _why(ar),
          [
            later,
            if (_update.failure?.problem != UpdateProblem.otherKey) ...[
              TextButton(onPressed: _browser, child: Text(tx('من المتصفح', 'In the browser'))),
              main(_update.failure?.problem == UpdateProblem.dropped ? tx('كمّل', 'Go on') : tx('جرّب تاني', 'Try again'), _start),
            ],
          ],
        ),
    };
    return Material(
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
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              _noBrowser && !_update.busy
                  ? tx('المتصفح ما فتحش. افتح العنوان ده: ${release.download}', 'The browser did not open. Go to: ${release.download}')
                  : text,
              style: theme.textTheme.bodySmall,
            ),
            if (_update.busy) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(key: const ValueKey('update-progress'), value: step == UpdateStep.downloading ? _part : null),
            ],
            if (buttons.isNotEmpty) ...[
              const SizedBox(height: 10),
              // Three buttons do not fit beside each other on a narrow phone with large letters.
              Wrap(alignment: WrapAlignment.end, spacing: 8, children: buttons),
            ],
          ],
        ),
      ),
    );
  }

  double? get _part {
    final total = _update.total;
    return total == null || total == 0 ? null : (_update.arrived / total).clamp(0.0, 1.0);
  }

  String _sizes(bool ar) {
    String mega(int bytes) => (bytes / (1 << 20)).toStringAsFixed(0);
    final total = _update.total, part = _part;
    if (total == null || part == null) return ar ? 'نزل ${mega(_update.arrived)} ميجا' : '${mega(_update.arrived)} MB so far';
    final percent = (part * 100).floor();
    return ar
        ? 'نزل $percent% (${mega(_update.arrived)} من ${mega(total)} ميجا). سيب التطبيق مفتوح.'
        : '$percent% (${mega(_update.arrived)} of ${mega(total)} MB). Keep the app open.';
  }

  String _why(bool ar) {
    final failure = _update.failure;
    final needed = failure?.needed;
    return switch (failure?.problem) {
      UpdateProblem.dropped => ar
          ? 'الاتصال بالسيرفر قطع. اللي نزل محفوظ: قرّب من الواي فاي ودوس كمّل.'
          : 'The connection to the server dropped. What arrived is kept: get closer to the Wi-Fi and tap Go on.',
      UpdateProblem.noRoom => ar
          ? 'مفيش مساحة كفاية على الموبايل${needed == null ? '' : '. محتاج حوالي ${needed >> 20} ميجا فاضية'}. امسح صور أو فيديوهات وجرّب تاني.'
          : 'Not enough room on the phone${needed == null ? '' : ': about ${needed >> 20} MB must be free'}. Delete photos or videos and try again.',
      UpdateProblem.notThere => ar
          ? 'ملف النسخة الجديدة مش على السيرفر دلوقتي. جرّب بعد شوية، ولو فضلت كده كلّم الأدمن.'
          : 'The new version is not on the server now. Try again later, and tell the admin if it stays so.',
      UpdateProblem.broken => ar ? 'الملف موصلش سليم واتمسح. جرّب تاني.' : 'The file did not arrive whole and was deleted. Try again.',
      UpdateProblem.otherKey => ar
          ? 'الموبايل هيرفض النسخة دي لأنها متوقّعة بمفتاح تاني. كلّم الأدمن، ومتشيلش التطبيق قبل ما شغلك كله يتبعت.'
          : 'The phone would refuse this version: it is signed with another key. Tell the admin, and do not remove the app before all your work is sent.',
      UpdateProblem.notOpened || null => ar
          ? 'شاشة التثبيت مفتحتش. جرّب تاني، أو نزّل النسخة من المتصفح.'
          : 'The install screen did not open. Try again, or download it in the browser.',
    };
  }
}
