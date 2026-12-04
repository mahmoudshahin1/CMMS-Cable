import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Unified search field with ≥ 48 dp height and an accessible clear action.
class AppSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final String? semanticsLabel;

  const AppSearchField({
    super.key,
    this.controller,
    required this.hintText,
    this.onChanged,
    this.onClear,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    Widget buildField(bool hasText) {
      return Semantics(
        textField: true,
        label: semanticsLabel ?? hintText,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            style: AppText.body(context).copyWith(color: colors.ink),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: hintText,
              prefixIcon: Icon(
                Icons.search_rounded,
                size: AppIconSize.md,
                color: colors.inkMuted,
              ),
              suffixIcon: hasText
                  ? Semantics(
                      button: true,
                      label: MaterialLocalizations.of(context)
                          .deleteButtonTooltip,
                      child: IconButton(
                        onPressed: () {
                          controller?.clear();
                          onChanged?.call('');
                          onClear?.call();
                        },
                        icon: Icon(
                          Icons.close_rounded,
                          size: AppIconSize.md,
                          color: colors.inkMuted,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                      ),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: 12,
              ),
            ),
          ),
        ),
      );
    }

    if (controller == null) {
      return buildField(false);
    }

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller!,
      builder: (_, value, __) => buildField(value.text.isNotEmpty),
    );
  }
}
