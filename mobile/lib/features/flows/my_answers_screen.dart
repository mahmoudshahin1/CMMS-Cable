import 'package:flutter/material.dart';

import '../../core/design/app_typography.dart';
import '../../core/design/cmms_colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/localization/app_strings.dart';
import '../notifications/open_order.dart';
import '../requests/presentation/screens/request_detail_screen.dart';
import 'flow_question_tile.dart';
import 'flow_repository.dart';

/// Everything the flows are asking the signed-in person.
class MyAnswersScreen extends StatefulWidget {
  final MyAnswers? answers;
  const MyAnswersScreen({super.key, this.answers});

  @override
  State<MyAnswersScreen> createState() => _MyAnswersScreenState();
}

class _MyAnswersScreenState extends State<MyAnswersScreen> {
  late final MyAnswers _answers = widget.answers ?? MyAnswers.instance;
  bool _loaded = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _answers.refresh();
      if (mounted) setState(() => (_loaded = true, _error = null));
    } catch (e) {
      if (!mounted) return;
      setState(() => (_loaded = true, _error = e));
      // The list on the page may be old: said, not hidden.
      if (_answers.items.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context.isArabic))));
      }
    }
  }

  /// The question may be gone from the list with its message: said here then.
  Future<void> _gone(String id, String why) async {
    await _load();
    if (!mounted || _answers.items.any((q) => q.id == id)) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(why)));
  }

  void _open(FlowQuestion q) {
    if (q.subject == 'order') {
      openNotifiedOrder(context, q.subjectId);
    } else if (q.subject == 'request') {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RequestDetailScreen(requestId: q.subjectId)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    return Scaffold(
      body: ListenableBuilder(
        listenable: _answers,
        builder: (context, _) {
          final sorted = [..._answers.items.where((q) => q.asked), ..._answers.items.where((q) => !q.asked)];
          return Column(children: [
            ScreenHeader.compact(title: isAr ? 'مستني ردي' : 'Waiting for me'),
          Expanded(
            child: !_loaded && _answers.items.isEmpty
                ? const LoadingView(itemCount: 3)
                : _error != null && _answers.items.isEmpty
                    ? ErrorView(message: friendlyError(_error!, isAr), onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(AppSpace.sm),
                          children: [
                            if (_answers.items.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(AppSpace.xl),
                                child: Text(
                                  isAr ? 'مفيش حاجة مستنياك.' : 'Nothing is waiting for you.',
                                  textAlign: TextAlign.center,
                                  style: AppText.body(context, color: colors.inkMuted),
                                ),
                              ),
                            for (final (i, q) in sorted.indexed) ...[
                              if (!q.asked && (i == 0 || sorted[i - 1].asked))
                                SectionHeader(title: isAr ? 'مستنية ناس تانية، وتقدر ترد مكانهم' : 'Waiting for others; you may answer in their place'),
                              Padding(
                                key: ValueKey(q.id),
                                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                                child: AppCard(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                    InkWell(
                                      onTap: q.subject == 'internal_stop' ? null : () => _open(q),
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(q.about, style: AppText.heading(context, color: colors.brand)),
                                        Text(
                                          [if (q.onTrial) (isAr ? 'تجربة' : 'Trial'), q.flow(isAr)].join(' · '),
                                          style: AppText.caption(context, color: colors.inkMuted),
                                        ),
                                        if (q.details.isNotEmpty) Text(q.details, style: AppText.body(context)),
                                      ]),
                                    ),
                                    const SizedBox(height: AppSpace.sm),
                                    FlowQuestionTile(question: q, repository: _answers.repository, onAnswered: _load, onStale: (why) => _gone(q.id, why)),
                                  ]),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
          ),
          ]);
        },
      ),
    );
  }
}
