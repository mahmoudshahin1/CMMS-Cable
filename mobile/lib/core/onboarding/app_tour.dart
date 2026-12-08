import 'package:flutter/material.dart';
import '../design/cmms_colors.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../features/auth/domain/enums/user_role.dart';
import '../database/hive_boxes.dart';
import '../localization/app_strings.dart';
import '../widgets/c_brand_header.dart';
import '../widgets/c_kit.dart';
import '../design/components/components.dart';

/// One page of the guided tour.
class TourStep {
  final IconData icon;
  final String titleKey;
  final String bodyKey;
  const TourStep(this.icon, this.titleKey, this.bodyKey);
}

/// Role-specific guided tour shown once after the first sign-in and
/// re-launchable from Settings.
class AppTour {
  AppTour._();

  static String _seenKey(UserRole role) => 'tour_seen_${role.name}';

  static bool hasSeen(UserRole role) {
    try {
      return Hive.box(HiveBoxes.settingsBox)
              .get(_seenKey(role), defaultValue: false) ==
          true;
    } catch (_) {
      return true; // never block the app if storage is unavailable
    }
  }

  static Future<void> markSeen(UserRole role) async {
    try {
      await Hive.box(HiveBoxes.settingsBox).put(_seenKey(role), true);
    } catch (_) {}
  }

  static List<TourStep> stepsFor(UserRole role) {
    const welcome = TourStep(
        Icons.waving_hand_rounded, 'tour_welcome_title', 'tour_welcome_body');
    const nav = TourStep(
        Icons.dashboard_customize_rounded, 'tour_nav_title', 'tour_nav_body');
    const done = TourStep(
        Icons.check_circle_rounded, 'tour_done_title', 'tour_done_body');
    switch (role) {
      case UserRole.operator:
        return const [
          welcome,
          nav,
          TourStep(Icons.qr_code_scanner_rounded, 'tour_op_scan_title',
              'tour_op_scan_body'),
          TourStep(Icons.warning_amber_rounded, 'tour_op_report_title',
              'tour_op_report_body'),
          TourStep(Icons.fact_check_rounded, 'tour_op_verify_title',
              'tour_op_verify_body'),
          done,
        ];
      case UserRole.maintenanceTech:
        return const [
          welcome,
          nav,
          TourStep(Icons.assignment_turned_in_rounded, 'tour_tech_tasks_title',
              'tour_tech_tasks_body'),
          TourStep(Icons.build_circle_rounded, 'tour_tech_repair_title',
              'tour_tech_repair_body'),
          TourStep(Icons.mic_rounded, 'tour_tech_notes_title',
              'tour_tech_notes_body'),
          done,
        ];
      case UserRole.maintenanceSupervisor:
      case UserRole.maintenanceEngineer:
      case UserRole.productionSupervisor:
      case UserRole.productionEngineer:
        return const [
          welcome,
          nav,
          TourStep(Icons.factory_rounded, 'tour_sup_floor_title',
              'tour_sup_floor_body'),
          TourStep(Icons.person_add_alt_1_rounded, 'tour_sup_assign_title',
              'tour_sup_assign_body'),
          TourStep(Icons.verified_rounded, 'tour_sup_close_title',
              'tour_sup_close_body'),
          done,
        ];
      case UserRole.plantManager:
        return const [
          welcome,
          nav,
          TourStep(Icons.insights_rounded, 'tour_mgr_kpi_title',
              'tour_mgr_kpi_body'),
          TourStep(Icons.factory_rounded, 'tour_sup_floor_title',
              'tour_sup_floor_body'),
          done,
        ];
    }
  }

  /// Shows the tour once for [role] (no-op if already seen unless [force]).
  static Future<void> showIfNeeded(
    BuildContext context,
    UserRole role, {
    bool force = false,
  }) async {
    if (!force && hasSeen(role)) return;
    await show(context, role);
  }

  static Future<void> show(BuildContext context, UserRole role) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'tour',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, _, __) => _TourDialog(role: role),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(anim),
          child: child,
        ),
      ),
    );
    await markSeen(role);
  }
}

class _TourDialog extends StatefulWidget {
  final UserRole role;
  const _TourDialog({required this.role});

  @override
  State<_TourDialog> createState() => _TourDialogState();
}

class _TourDialogState extends State<_TourDialog> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = AppTour.stepsFor(widget.role);
    final last = _page == steps.length - 1;
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 22),
          // Height follows the content (header ~144 + text + controls); the body
          // scrolls at large text scales instead of leaving a gap at 1.0.
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 385),
          decoration: BoxDecoration(
            color: cCardColor(context),
            borderRadius: BorderRadius.circular(28),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: steps.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (ctx, i) => _StepPage(step: steps[i]),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < steps.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 22 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: i == _page
                            ? CmmsColors.of(context).brand
                            : cMutedColor(context).withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Row(
                  children: [
                    if (!last)
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(context.tr('tour_skip')),
                      ),
                    if (!last) const SizedBox(width: 8),
                    Expanded(
                      child: AppButton.primary(
                        key: const Key('tour_next_btn'),
                        expanded: true,
                        label: last
                            ? context.tr('tour_start')
                            : context.tr('tour_next'),
                        onPressed: () {
                          if (last) {
                            Navigator.of(context).pop();
                          } else {
                            _controller.nextPage(
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOut,
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepPage extends StatelessWidget {
  final TourStep step;
  const _StepPage({required this.step});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CBrandHeader(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(step.icon, color: Colors.white, size: 42),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
            child: Column(
              children: [
                Text(
                  context.tr(step.titleKey),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  context.tr(step.bodyKey),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 14,
                    height: 1.6,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
