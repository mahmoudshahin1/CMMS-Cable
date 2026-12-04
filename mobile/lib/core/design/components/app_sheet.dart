import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Shows a standardized keyboard-safe modal bottom sheet with a drag handle,
/// title header, scrollable [body], and optional pinned [actions].
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder body,
  List<Widget> actions = const [],
  String? subtitle,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showCloseButton = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => AppSheet(
      title: title,
      subtitle: subtitle,
      actions: actions,
      showCloseButton: showCloseButton,
      body: body(sheetContext),
    ),
  );
}

/// Standardized bottom sheet container used by [showAppSheet] and custom
/// stateful sheets.
class AppSheet extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final bool showCloseButton;

  const AppSheet({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const [],
    this.showCloseButton = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final mq = MediaQuery.of(context);
    final maxHeight = mq.size.height * 0.9;

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(
                    top: AppSpace.sm + 2,
                    bottom: AppSpace.xs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: AppRadius.pillAll,
                  ),
                ),
              ),
              // Title row
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppSpace.md,
                  AppSpace.xs,
                  AppSpace.xs,
                  AppSpace.sm,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.title(context).copyWith(
                              color: colors.ink,
                            ),
                          ),
                          if (subtitle != null && subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption(context).copyWith(
                                color: colors.inkMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (showCloseButton)
                      Semantics(
                        button: true,
                        label: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        child: IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: colors.inkMuted,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.border),
              // Scrollable body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpace.md),
                  child: body,
                ),
              ),
              // Pinned actions
              if (actions.isNotEmpty) ...[
                Divider(height: 1, color: colors.border),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: actions.length == 1
                        ? actions.first
                        : Row(
                            children: [
                              for (int i = 0; i < actions.length; i++) ...[
                                if (i > 0)
                                  const SizedBox(width: AppSpace.sm + 4),
                                Expanded(child: actions[i]),
                              ],
                            ],
                          ),
                  ),
                ),
              ] else
                const SafeArea(top: false, child: SizedBox(height: AppSpace.sm)),
            ],
          ),
        ),
      ),
    );
  }
}
