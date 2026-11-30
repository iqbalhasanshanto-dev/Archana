import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';

/// Figma `Vault health` summary card (`09 · Overview` & `23 · Security center`).
class VaultHealthCard extends StatelessWidget {
  const VaultHealthCard({
    super.key,
    required this.score,
    required this.strongCount,
    required this.attentionCount,
    this.onTapAttention,
  });

  final int score;
  final int strongCount;
  final int attentionCount;
  final VoidCallback? onTapAttention;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final subtitle = score >= 85
        ? 'Looking good. Let’s make it great.'
        : 'A few passwords can be strengthened.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ArcanaRadii.card),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'VAULT HEALTH',
                      style: ArcanaTextStyles.eyebrow(c.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$score',
                          style: ArcanaTextStyles.healthScore(c.accentText),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '/ 100',
                          style: ArcanaTextStyles.bodyLarge(c.textSecondary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.verified_user_outlined,
                size: 38,
                color: c.accentText,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: ArcanaTextStyles.bodyMedium(c.textPrimary),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (score / 100).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: c.progressTrack,
              valueColor: AlwaysStoppedAnimation<Color>(c.accent),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$strongCount strong',
                  style: ArcanaTextStyles.bodySmall(c.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onTapAttention,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                  child: Text(
                    attentionCount == 0
                        ? 'All clear →'
                        : '$attentionCount need attention →',
                    style: ArcanaTextStyles.bodySmall(
                      attentionCount == 0 ? c.success : c.warning,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Overview category tile (`82×100` compact card).
class VaultCategoryTile extends StatelessWidget {
  const VaultCategoryTile({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.onTap,
    this.accentColor,
  });

  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final fg = accentColor ?? c.accentText;
    final bg = accentColor != null ? c.tintOf(accentColor!) : c.iconTileBg;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: fg),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: ArcanaTextStyles.bodySmall(c.textPrimary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 3),
              Text(
                '$count items',
                style: ArcanaTextStyles.caption(c.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Standard vault/activity/folder list row (`70px` height with `42×42` tile).
class VaultItemRow extends StatelessWidget {
  const VaultItemRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.trailing,
    this.iconColor,
    this.iconBgColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? iconColor;
  final Color? iconBgColor;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconBgColor ?? c.iconTileBg,
                  borderRadius: BorderRadius.circular(ArcanaRadii.iconTile),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: iconColor ?? c.accentText,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: ArcanaTextStyles.caption(c.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: c.textSecondary,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Figma `Strong password status` banner shown below password inputs & in Login details.
class StrongPasswordBanner extends StatelessWidget {
  const StrongPasswordBanner({
    super.key,
    required this.text,
    this.isWarning = false,
  });

  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: ArcanaTextStyles.caption(isWarning ? c.warning : c.accentText),
      ),
    );
  }
}

/// Figma `38 · Card details` visual payment card preview (`210px` height).
class PaymentCardPreview extends StatelessWidget {
  const PaymentCardPreview({
    super.key,
    required this.cardName,
    required this.brand,
    required this.cardNumber,
    required this.cardholderName,
    required this.expiry,
    this.revealNumber = false,
  });

  final String cardName;
  final String brand;
  final String cardNumber;
  final String cardholderName;
  final String expiry;
  final bool revealNumber;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final cleanDigits = cardNumber.replaceAll(RegExp(r'\s+'), '');
    final last4 = cleanDigits.length >= 4
        ? cleanDigits.substring(cleanDigits.length - 4)
        : cleanDigits;
    final displayNumber = revealNumber
        ? _formatCardNumber(cleanDigits)
        : '••••  ••••  ••••  $last4';

    return Container(
      width: double.infinity,
      height: 204,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF161813),
        borderRadius: BorderRadius.circular(ArcanaRadii.card),
        border: Border.all(color: c.borderStrong),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1E2218),
            Color(0xFF121310),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  cardName,
                  style: ArcanaTextStyles.bodyMedium(const Color(0xFFF5F5F2)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                brand.toUpperCase(),
                style: ArcanaTextStyles.eyebrow(c.accent),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: 38,
            height: 28,
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.accent.withValues(alpha: 0.5)),
            ),
            child: Icon(Icons.memory_rounded, size: 18, color: c.accent),
          ),
          const Spacer(),
          Text(
            displayNumber,
            style: const TextStyle(
              fontFamily: ArcanaTextStyles.primaryFont,
              fontSize: 19,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w500,
              color: Color(0xFFF5F5F2),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  cardholderName.toUpperCase(),
                  style: ArcanaTextStyles.caption(const Color(0xFFA3A3A3)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                expiry,
                style: ArcanaTextStyles.caption(const Color(0xFFF5F5F2)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatCardNumber(String digits) {
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % 4 == 0) buf.write('  ');
      buf.write(digits[i]);
    }
    return buf.toString();
  }
}

/// Custom-styled Figma switch (`44×24`).
class ArcanaSwitch extends StatelessWidget {
  const ArcanaSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 44,
        height: 24,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? c.accent : c.progressTrack,
          borderRadius: BorderRadius.circular(12),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 160),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: value ? c.onAccent : c.surface,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}
