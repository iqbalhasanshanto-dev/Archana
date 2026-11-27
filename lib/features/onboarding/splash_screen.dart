import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../shared/widgets/arcana_logo.dart';

/// Matches Figma `01 · Arcana / Splash` (`1:569` Dark, `1:784` Light).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Scaffold(
      body: ArcanaSplashBackground(
        child: SafeArea(
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                const Spacer(flex: 3),
                const ArcanaLogoMark(size: 96),
                const SizedBox(height: 28),
                Text(
                  'Arcana',
                  textAlign: TextAlign.center,
                  style: ArcanaTextStyles.splashTitle(c.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Your digital life. Locked in.',
                  textAlign: TextAlign.center,
                  style: ArcanaTextStyles.bodyLarge(c.textSecondary),
                ),
                const Spacer(flex: 3),
                SizedBox(
                  width: 100,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      backgroundColor: c.progressTrack,
                      valueColor: AlwaysStoppedAnimation<Color>(c.accentSplash),
                    ),
                  ),
                ),
                const SizedBox(height: 36),
                Text(
                  'PRIVATE BY DESIGN',
                  style: ArcanaTextStyles.eyebrow(c.accentSplash),
                ),
                const SizedBox(height: 8),
                Text(
                  'Arcana 1.0',
                  style: ArcanaTextStyles.caption(c.textSecondary),
                ),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
