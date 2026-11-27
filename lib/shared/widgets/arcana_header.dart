import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import 'arcana_buttons.dart';

/// Standard screen header matching Figma `Header` (`1:3247`).
class ArcanaHeader extends StatelessWidget {
  const ArcanaHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.showBack = true,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final bool showBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (showBack) ...[
                ArcanaBackButton(onPressed: onBack),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  title,
                  style: ArcanaTextStyles.headerTitle(c.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ?trailing,
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 10),
            Text(
              subtitle!,
              style: ArcanaTextStyles.caption(c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// Standard section eyebrow label (e.g. `ITEM DETAILS`, `LOGIN CREDENTIALS`).
class ArcanaSectionEyebrow extends StatelessWidget {
  const ArcanaSectionEyebrow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: ArcanaTextStyles.eyebrow(context.arcana.textSecondary),
    );
  }
}

/// Standard zero-knowledge reassurance footer shown on item forms & settings.
class ArcanaEncryptionFooter extends StatelessWidget {
  const ArcanaEncryptionFooter({
    super.key,
    this.text = 'End-to-end encrypted. Only you hold the key.',
  });

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: ArcanaTextStyles.caption(context.arcana.textSecondary),
        ),
      ),
    );
  }
}
