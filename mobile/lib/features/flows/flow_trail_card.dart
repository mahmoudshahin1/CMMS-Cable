import 'package:flutter/material.dart';

import '../../core/design/app_typography.dart';
import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/localization/app_strings.dart';
import 'flow_question_tile.dart';
import 'flow_repository.dart';

/// What the flows asked about one report. Takes no room when nobody was asked
/// anything, or while the server is out of reach.
class FlowTrailCard extends StatefulWidget {
  /// "order" or "request".
  final String subject;
  final String subjectId;

  /// Changes whenever the report does, so the list is read again.
  final Object revision;
  final VoidCallback onAnswered;
  final FlowRepository repository;
  const FlowTrailCard({
    super.key,
    required this.subject,
    required this.subjectId,
    required this.revision,
    required this.onAnswered,
    this.repository = const FlowRepository(),
  });

  @override
  State<FlowTrailCard> createState() => _FlowTrailCardState();
}

class _FlowTrailCardState extends State<FlowTrailCard> {
  List<FlowQuestion> _questions = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FlowTrailCard old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision || old.subjectId != widget.subjectId) _load();
  }

  Future<void> _load() async {
    final id = widget.subjectId;
    try {
      final found = await widget.repository.about(widget.subject, id);
      if (mounted && id == widget.subjectId) setState(() => _questions = found);
    } catch (e) {
      debugPrint('FlowTrailCard: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_questions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.isArabic ? 'الموافقات والمهام' : 'Approvals and tasks', style: AppText.heading(context)),
          for (final q in _questions)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: FlowQuestionTile(
                key: ValueKey(q.id),
                question: q,
                repository: widget.repository,
                onStale: (_) => _load(),
                onAnswered: () {
                  _load();
                  MyAnswers.instance.tryRefresh();
                  widget.onAnswered();
                },
              ),
            ),
        ]),
      ),
    );
  }
}
