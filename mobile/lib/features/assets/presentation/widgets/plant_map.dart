import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/machine_model.dart';

enum _Look {
  running(7, Color(0xFF4CC79A), Color(0xFF1F9D72), Color(0xFF15785A)),
  repair(17, Color(0xFFB9A0EC), Color(0xFF7C5CD6), Color(0xFF573AAE)),
  partial(12, Color(0xFF7FD3E0), Color(0xFF1C93A8), Color(0xFF0E6676)),
  down(30, Color(0xFFF6907F), Color(0xFFF04E37), Color(0xFFB93524)),
  idle(7, Color(0xFFFBC35A), Color(0xFFDE9512), Color(0xFFAE720B));

  final double height;
  final Color top;
  final Color left;
  final Color right;
  const _Look(this.height, this.top, this.left, this.right);

  static _Look of(MachineStatus s) => switch (s) {
        MachineStatus.running => running,
        MachineStatus.underRepair => repair,
        MachineStatus.partial => partial,
        MachineStatus.downtimeMaintenance || MachineStatus.downtimeProcess => down,
        _ => idle,
      };
}

int _columns(int count) => math.min(6, math.max(1, math.sqrt(count * 1.7).ceil()));

/// One department seen from above at an angle: a block for each machine. Height
/// says the same as colour (tall and red = stopped).
class DepartmentBlocks extends StatelessWidget {
  final String name;
  final List<MachineModel> machines;
  final VoidCallback onTap;
  const DepartmentBlocks({super.key, required this.name, required this.machines, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final looks = [for (final m in [...machines]..sort((a, b) => a.code.compareTo(b.code))) _Look.of(m.status)];
    final bad = looks.where((l) => l == _Look.down || l == _Look.repair).length;
    final cols = _columns(looks.length), rows = math.max(1, (looks.length / cols).ceil());
    final summary = bad == 0
        ? (isAr ? '${looks.length} شغالين' : 'all ${looks.length} running')
        : (isAr ? '$bad من ${looks.length} واقفة' : '$bad of ${looks.length} stopped');
    return AppCard(
      onTap: onTap,
      semanticsLabel: '$name. $summary',
      padding: const EdgeInsets.fromLTRB(AppSpace.xs, AppSpace.xs, AppSpace.xs, AppSpace.sm),
      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
        SizedBox(
          height: 104,
          width: double.infinity,
          child: CustomPaint(painter: _BlocksPainter(looks: looks, cols: cols, rows: rows, floor: colors.border)),
        ),
        const SizedBox(height: AppSpace.xxs),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.label(context)),
        Text(summary, style: AppText.caption(context, color: bad > 0 ? colors.danger : colors.inkMuted)),
      ]),
    );
  }
}

class _BlocksPainter extends CustomPainter {
  final List<_Look> looks;
  final int cols;
  final int rows;
  final Color floor;
  const _BlocksPainter({required this.looks, required this.cols, required this.rows, required this.floor});
  static const double _unit = 21, _cos = 0.866, _gap = 0.13, _slab = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final width = (cols + rows) * _unit * _cos;
    final height = (cols + rows) * _unit / 2 + _slab + _Look.down.height;
    final scale = math.min(1.15, math.min(size.width / width, size.height / height));
    canvas
      ..translate((size.width - width * scale) / 2, size.height - height * scale)
      ..scale(scale)
      ..translate(rows * _unit * _cos, _Look.down.height);
    _box(canvas, 0, 0, cols.toDouble(), rows.toDouble(), -_slab, 0, floor,
        Color.lerp(floor, Colors.black, 0.12)!, Color.lerp(floor, Colors.black, 0.24)!);
    // From the back, so nearer blocks cover the ones behind them.
    for (var i = 0; i < looks.length; i++) {
      final x = i % cols + _gap, y = i ~/ cols + _gap;
      final look = looks[i];
      _box(canvas, x, y, 1 - _gap * 2, 1 - _gap * 2, 0, look.height, look.top, look.left, look.right);
    }
  }

  void _box(Canvas canvas, double x, double y, double w, double d, double from, double to, Color top, Color left, Color right) {
    Offset at(double px, double py, double z) => Offset((px - py) * _unit * _cos, (px + py) * _unit / 2 - z);
    void face(List<Offset> points, Color color) =>
        canvas.drawPath(Path()..addPolygon(points, true), Paint()..color = color);
    face([at(x, y + d, to), at(x + w, y + d, to), at(x + w, y + d, from), at(x, y + d, from)], left);
    face([at(x + w, y, to), at(x + w, y + d, to), at(x + w, y + d, from), at(x + w, y, from)], right);
    face([at(x, y, to), at(x + w, y, to), at(x + w, y + d, to), at(x, y + d, to)], top);
  }

  @override
  bool shouldRepaint(_BlocksPainter old) =>
      old.cols != cols || old.floor != floor || old.looks.length != looks.length ||
      [for (var i = 0; i < looks.length; i++) looks[i] != old.looks[i]].contains(true);
}
