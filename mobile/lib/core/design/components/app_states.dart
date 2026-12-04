import 'package:flutter/material.dart';

import '../../localization/app_strings.dart';
import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'app_button.dart';

/// Skeleton loading placeholder list using neutral surface tones.
class LoadingView extends StatelessWidget {
  final int itemCount;
  final String? label;

  const LoadingView({
    super.key,
    this.itemCount = 4,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final barColor = colors.surfaceAlt;

    return Semantics(
      label: label ?? context.tr('loading'),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpace.md),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: AppSpace.sm + 4),
        itemBuilder: (_, __) => Container(
          padding: const EdgeInsets.all(AppSpace.md),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: AppRadius.lgAll,
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 84,
                    height: 12,
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: AppRadius.smAll,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Container(
                    width: 60,
                    height: 18,
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: AppRadius.pillAll,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.sm),
              Container(
                width: double.infinity,
                height: 16,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: AppRadius.smAll,
                ),
              ),
              const SizedBox(height: AppSpace.xs + 2),
              Container(
                width: 180,
                height: 12,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: AppRadius.smAll,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Consistent empty state with icon, title, optional subtitle, and optional CTA.
class EmptyView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  const EmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: AppRadius.lgAll,
                border: Border.all(color: colors.border),
              ),
              child: Icon(icon, size: 28, color: colors.inkMuted),
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppText.heading(context).copyWith(color: colors.ink),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: AppSpace.xs + 2),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: AppText.body(context).copyWith(color: colors.inkMuted),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: AppSpace.md),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Consistent error state with retry action.
class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final String? title;
  final String? retryLabel;

  const ErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.title,
    this.retryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final effectiveRetry = retryLabel ?? context.tr('retry');

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.12),
                borderRadius: AppRadius.lgAll,
                border: Border.all(color: colors.danger.withValues(alpha: 0.3)),
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: 28,
                color: colors.danger,
              ),
            ),
            if (title != null && title!.isNotEmpty) ...[
              const SizedBox(height: AppSpace.md),
              Text(
                title!,
                textAlign: TextAlign.center,
                style: AppText.heading(context).copyWith(color: colors.ink),
              ),
            ],
            const SizedBox(height: AppSpace.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.body(context).copyWith(color: colors.inkMuted),
            ),
            const SizedBox(height: AppSpace.md),
            AppButton.tonal(
              label: effectiveRetry,
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
