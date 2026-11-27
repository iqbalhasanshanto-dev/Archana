import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';

/// Standard Figma form input (`52px` single-line, `112px` multiline, `16px` radius).
class ArcanaTextField extends StatefulWidget {
  const ArcanaTextField({
    super.key,
    this.controller,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.obscureText = false,
    this.showVisibilityToggle = false,
    this.multiline = false,
    this.readOnly = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.trailing,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final bool obscureText;
  final bool showVisibilityToggle;
  final bool multiline;
  final bool readOnly;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;

  @override
  State<ArcanaTextField> createState() => _ArcanaTextFieldState();
}

class _ArcanaTextFieldState extends State<ArcanaTextField> {
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label != null) ...[
          Text(
            widget.label!,
            style: ArcanaTextStyles.bodySmall(
              hasError ? c.danger : c.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Container(
          constraints: BoxConstraints(
            minHeight: widget.multiline
                ? ArcanaSpacing.notesMinHeight
                : ArcanaSpacing.inputHeight,
          ),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(ArcanaRadii.input),
            border: Border.all(
              color: hasError ? c.danger : c.border,
              width: hasError ? 1.4 : 1,
            ),
          ),
          alignment: widget.multiline ? Alignment.topLeft : Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: widget.multiline
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  obscureText: _obscured,
                  readOnly: widget.readOnly,
                  maxLines: widget.multiline ? 5 : 1,
                  minLines: widget.multiline ? 4 : 1,
                  keyboardType: widget.keyboardType,
                  textInputAction: widget.textInputAction,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                  cursorColor: c.accentText,
                  decoration: InputDecoration(
                    hintText: widget.hintText,
                    hintStyle: ArcanaTextStyles.bodyMedium(c.textMuted),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              if (widget.showVisibilityToggle)
                IconButton(
                  tooltip: _obscured ? 'Reveal' : 'Hide',
                  icon: Icon(
                    _obscured
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                    color: c.textSecondary,
                  ),
                  onPressed: () => setState(() => _obscured = !_obscured),
                ),
              if (widget.trailing != null) widget.trailing!,
            ],
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Text(
            widget.errorText!,
            style: ArcanaTextStyles.caption(c.danger),
          ),
        ] else if (widget.helperText != null) ...[
          const SizedBox(height: 6),
          Text(
            widget.helperText!,
            style: ArcanaTextStyles.caption(c.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// Figma `48px` rounded search input (`Search your vault`, `Search activity`).
class ArcanaSearchBar extends StatelessWidget {
  const ArcanaSearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Container(
      height: ArcanaSpacing.searchHeight,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ArcanaRadii.input),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          Icon(Icons.search_rounded, size: 20, color: c.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: ArcanaTextStyles.bodyMedium(c.textPrimary),
              cursorColor: c.accentText,
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: ArcanaTextStyles.bodyMedium(c.textSecondary),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              icon: Icon(Icons.close_rounded, size: 18, color: c.textSecondary),
              onPressed: () {
                controller.clear();
                onChanged?.call('');
              },
            ),
        ],
      ),
    );
  }
}
