import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';

/// Matches Figma `11 · Arcana / All activity` (`1:53` Dark, `1:1124` Light).
class AllActivityScreen extends StatefulWidget {
  const AllActivityScreen({
    super.key,
    required this.controller,
  });

  final VaultController controller;

  @override
  State<AllActivityScreen> createState() => _AllActivityScreenState();
}

class _AllActivityScreenState extends State<AllActivityScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final q = _searchCtrl.text.trim().toLowerCase();

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final filtered = widget.controller.activities.where((a) {
          if (q.isEmpty) return true;
          return a.title.toLowerCase().contains(q) ||
              a.action.toLowerCase().contains(q);
        }).toList();

        return Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: ArcanaResponsive.mobileMaxContentWidth,
                ),
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: ArcanaHeader(title: 'All activity'),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: ArcanaSearchBar(
                        controller: _searchCtrl,
                        hintText: 'Search activity',
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                        children: [
                          const ArcanaSectionEyebrow('RECENT'),
                          const SizedBox(height: 12),
                          if (filtered.isEmpty)
                            Text(
                              'No activity recorded yet.',
                              style:
                                  ArcanaTextStyles.bodySmall(c.textSecondary),
                            )
                          else
                            for (final entry in filtered) ...[
                              VaultItemRow(
                                icon: Icons.history_rounded,
                                title: entry.title,
                                subtitle:
                                    '${entry.action} · ${_formatTime(entry.createdAt)}',
                              ),
                              const SizedBox(height: 10),
                            ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
