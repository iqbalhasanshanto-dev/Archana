import 'package:flutter/material.dart';

import '../features/onboarding/appearance_screen.dart';
import '../features/onboarding/auth_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/onboarding/personal_details_screen.dart';
import '../features/onboarding/splash_screen.dart';
import '../features/onboarding/verification_screen.dart';
import 'arcana_shell.dart';
import 'vault_controller.dart';

enum _OnboardingStep {
  intro,
  verification,
  personalDetails,
  appearance,
}

/// Lock-state guarded root router controlling Splash -> Onboarding/Setup ->
/// Auth/Unlock -> Unlocked Shell transitions.
class ArcanaRouter extends StatefulWidget {
  const ArcanaRouter({
    super.key,
    required this.controller,
  });

  final VaultController controller;

  @override
  State<ArcanaRouter> createState() => _ArcanaRouterState();
}

class _ArcanaRouterState extends State<ArcanaRouter> {
  _OnboardingStep _onboardingStep = _OnboardingStep.intro;
  String _pendingEmail = '';
  late VaultAuthStage _lastStage;

  @override
  void initState() {
    super.initState();
    _lastStage = widget.controller.stage;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ArcanaRouter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _lastStage = widget.controller.stage;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final current = widget.controller.stage;
    if (current == VaultAuthStage.onboarding &&
        _lastStage != VaultAuthStage.onboarding &&
        !widget.controller.hasExistingVault) {
      _onboardingStep = _OnboardingStep.intro;
      _pendingEmail = '';
    }
    _lastStage = current;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        switch (widget.controller.stage) {
          case VaultAuthStage.splash:
            return const SplashScreen();

          case VaultAuthStage.onboarding:
            return switch (_onboardingStep) {
              _OnboardingStep.intro => OnboardingScreen(
                  onGetStarted: () => setState(
                    () => _onboardingStep = _OnboardingStep.verification,
                  ),
                  onSignIn: () => widget.controller.setStage(VaultAuthStage.auth),
                ),
              _OnboardingStep.verification => VerificationScreen(
                  controller: widget.controller,
                  email: _pendingEmail,
                  onBack: () => setState(
                    () => _onboardingStep = _OnboardingStep.intro,
                  ),
                  onVerified: (email) => setState(() {
                    _pendingEmail = email;
                    _onboardingStep = _OnboardingStep.personalDetails;
                  }),
                ),
              _OnboardingStep.personalDetails => PersonalDetailsScreen(
                  controller: widget.controller,
                  verifiedEmail: _pendingEmail,
                  onBack: () => setState(
                    () => _onboardingStep = _OnboardingStep.verification,
                  ),
                  onCompleted: () => setState(
                    () => _onboardingStep = _OnboardingStep.appearance,
                  ),
                ),
              _OnboardingStep.appearance => AppearanceScreen(
                  selectedMode: widget.controller.themeMode,
                  onSelectMode: widget.controller.setThemeMode,
                  onContinue: widget.controller.completeOnboarding,
                ),
            };

          case VaultAuthStage.auth:
            return AuthScreen(
              controller: widget.controller,
              onBack: widget.controller.hasExistingVault
                  ? null
                  : () =>
                      widget.controller.setStage(VaultAuthStage.onboarding),
              onCreateAccount: () {
                setState(() => _onboardingStep = _OnboardingStep.verification);
                widget.controller.setStage(VaultAuthStage.onboarding);
              },
            );

          case VaultAuthStage.unlocked:
            return ArcanaShell(controller: widget.controller);
        }
      },
    );
  }
}
