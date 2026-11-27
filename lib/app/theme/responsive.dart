import 'package:flutter/widgets.dart';

/// Responsive layout breakpoints adapting the `412×917` mobile Figma baseline
/// to macOS desktop split-view / sidebar shells.
abstract final class ArcanaResponsive {
  static const double desktopBreakpoint = 840;
  static const double mobileMaxContentWidth = 460;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= desktopBreakpoint;

  static EdgeInsets screenPadding(BuildContext context) {
    if (isDesktop(context)) {
      return const EdgeInsets.symmetric(horizontal: 32, vertical: 24);
    }
    return const EdgeInsets.symmetric(horizontal: 24);
  }
}
