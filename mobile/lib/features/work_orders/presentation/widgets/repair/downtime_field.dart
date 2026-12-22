import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/utils/digits.dart';

/// How long the machine was stopped. Counted from the report unless the
/// technician writes another number; null means "as counted".
class DowntimeField extends StatefulWidget {
  final DateTime reportedAt;
  final ValueChanged<int?> onChanged;
  const DowntimeField({
    super.key,
    required this.reportedAt,
    required this.onChanged,
  });

  @override
  State<DowntimeField> createState() => _DowntimeFieldState();
}

class _DowntimeFieldState extends State<DowntimeField> {
  final _controller = TextEditingController();
  bool _editing = false;

  int get _counted =>
      DateTime.now().difference(widget.reportedAt).inMinutes.clamp(0, 999999);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    if (_editing) {
      return TextField(
        key: const Key('downtime_field'),
        controller: _controller,
        keyboardType: TextInputType.number,
        onChanged: (v) => widget.onChanged(int.tryParse(normalizeDigits(v))),
        decoration: InputDecoration(
          labelText: context.tr('repair_downtime_label'),
          prefixIcon: const Icon(Icons.timer_outlined),
        ),
      );
    }
    return Row(
      key: const Key('downtime_counted'),
      children: [
        Icon(Icons.timer_outlined, size: AppIconSize.md, color: colors.brand),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            isAr
                ? 'التوقف: $_counted دقيقة من وقت البلاغ'
                : 'Stopped: $_counted min since the report',
            style: AppText.body(context),
          ),
        ),
        TextButton(
          key: const Key('downtime_edit_btn'),
          onPressed: () => setState(() {
            _controller.text = '$_counted';
            _editing = true;
          }),
          child: Text(isAr ? 'تعديل' : 'Edit'),
        ),
      ],
    );
  }
}
