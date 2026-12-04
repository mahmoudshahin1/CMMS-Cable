import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/assets/domain/enums/machine_status.dart';
import '../../features/work_orders/domain/enums/priority.dart';
import '../../features/work_orders/domain/enums/work_order_status.dart';
import '../theme/theme_cubit.dart';
import 'app_typography.dart';
import 'cmms_colors.dart';
import 'components/components.dart';
import 'tokens.dart';

/// Debug-only visual showcase of all CMMS-Cable design tokens and components.
/// Reachable from Settings only when `kDebugMode` is true.
class DesignGalleryScreen extends StatefulWidget {
  const DesignGalleryScreen({super.key});

  @override
  State<DesignGalleryScreen> createState() => _DesignGalleryScreenState();
}

class _DesignGalleryScreenState extends State<DesignGalleryScreen> {
  final _searchCtrl = TextEditingController();
  String _selectedTab = 'active';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(
        children: [
          ScreenHeader.hero(
            title: 'Design Gallery',
            subtitle: isDark ? 'Dark Theme · Tokens & Components' : 'Light Theme · Tokens & Components',
            leading: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
            actions: [
              IconButton(
                key: const Key('design_gallery_theme_toggle'),
                tooltip: isDark ? 'Light mode' : 'Dark mode',
                onPressed: () => context.read<ThemeCubit>().toggleTheme(),
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  color: Colors.white,
                ),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpace.md),
              children: [
                AppSearchField(
                  controller: _searchCtrl,
                  hintText: 'Search WO or machine code...',
                ),
                const SizedBox(height: AppSpace.sm + 4),
                SegmentedTabs<String>(
                  selected: _selectedTab,
                  onChanged: (v) => setState(() => _selectedTab = v),
                  items: const [
                    SegmentedTabItem(value: 'all', label: 'All', count: 18),
                    SegmentedTabItem(value: 'active', label: 'Active', count: 7),
                    SegmentedTabItem(value: 'overdue', label: 'Overdue', count: 2),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        label: 'Open WOs',
                        value: '7',
                        icon: Icons.assignment_outlined,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: StatTile(
                        label: 'MTTR Avg',
                        value: '42m',
                        icon: Icons.timer_outlined,
                        tone: colors.success,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: StatTile(
                        label: 'Stopped',
                        value: '2',
                        icon: Icons.warning_amber_rounded,
                        tone: colors.danger,
                        onTap: () {},
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                SectionHeader(
                  title: 'Priority Queue',
                  count: 2,
                  actionLabel: 'View all',
                  onAction: () {},
                ),
                const SizedBox(height: AppSpace.xs),
                RecordRow(
                  code: 'WO-1042 · DRW-01',
                  title: 'Main drive belt tension drop',
                  subtitle: 'Drawing · Assigned to M. Hassan',
                  accentColor: colors.danger,
                  badges: [
                    StatusChip.workOrder(
                      context,
                      WorkOrderStatus.inProgress,
                      compact: true,
                    ),
                    const PriorityChip(
                      priority: Priority.critical,
                      compact: true,
                    ),
                  ],
                  onTap: () {},
                ),
                const SizedBox(height: AppSpace.md),
                const SectionHeader(title: 'Status & Priority Chips'),
                const SizedBox(height: AppSpace.xs),
                Wrap(
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  children: [
                    StatusChip.workOrder(context, WorkOrderStatus.open),
                    StatusChip.workOrder(context, WorkOrderStatus.assigned),
                    StatusChip.workOrder(context, WorkOrderStatus.inProgress),
                    StatusChip.workOrder(context, WorkOrderStatus.pendingParts),
                    StatusChip.workOrder(context, WorkOrderStatus.completed),
                    StatusChip.machine(context, MachineStatus.running),
                    StatusChip.machine(context, MachineStatus.downtimeMaintenance),
                    StatusChip.ticket(context, 'open'),
                    const PriorityChip(priority: Priority.critical),
                    const PriorityChip(priority: Priority.high),
                    const PriorityChip(priority: Priority.medium),
                    const PriorityChip(priority: Priority.low),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                const SectionHeader(title: 'Typography & Cards'),
                const SizedBox(height: AppSpace.xs),
                AppCard(
                  variant: AppCardVariant.outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Display 28/700', style: AppText.display(context)),
                      Text('Title 20/700', style: AppText.title(context)),
                      Text('Heading 16/700', style: AppText.heading(context)),
                      Text('Body 15/400', style: AppText.body(context)),
                      Text('Label 13/600', style: AppText.label(context)),
                      Text('Caption 12/500', style: AppText.caption(context)),
                      const Divider(height: AppSpace.lg),
                      const KeyValueRow(
                        icon: Icons.precision_manufacturing_outlined,
                        label: 'Machine',
                        value: 'DRW-01',
                        showDivider: true,
                      ),
                      const KeyValueRow(
                        icon: Icons.person_outline_rounded,
                        label: 'Technician',
                        value: 'M. Hassan',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                const SectionHeader(title: 'Buttons & Sheet'),
                const SizedBox(height: AppSpace.xs),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    AppButton.primary(label: 'Primary', onPressed: () {}),
                    AppButton.tonal(label: 'Tonal', onPressed: () {}),
                    AppButton.outline(label: 'Outline', onPressed: () {}),
                    AppButton.danger(label: 'Danger', onPressed: () {}),
                    AppButton.text(label: 'Text', onPressed: () {}),
                    AppButton.tonal(
                      label: 'Preview Sheet',
                      icon: Icons.layers_outlined,
                      onPressed: () => showAppSheet<void>(
                        context,
                        title: 'Sample Bottom Sheet',
                        subtitle: 'Keyboard-safe with pinned actions',
                        body: (_) => Text(
                          'Standardized AppSheet container for all 21 CMMS sheets.',
                          style: AppText.body(context),
                        ),
                        actions: [
                          AppButton.outline(
                            label: 'Cancel',
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                          AppButton.primary(
                            label: 'Confirm',
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
              ],
            ),
          ),
          StickyActionBar(
            secondary: AppButton.outline(label: 'Hold', onPressed: () {}),
            primary: AppButton.primary(
              label: 'Complete Repair',
              icon: Icons.check_rounded,
              onPressed: () {},
            ),
          ),
        ],
      ),
    );
  }
}
