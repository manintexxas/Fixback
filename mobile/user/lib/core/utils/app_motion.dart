import 'package:flutter/widgets.dart';

abstract final class AppMotion {
  // Interaction
  static const Duration press = Duration(milliseconds: 120);
  static const Duration status = Duration(milliseconds: 160);

  // Entrance
  static const Duration headerEntrance = Duration(milliseconds: 220);
  static const Duration cardEntrance = Duration(milliseconds: 240);
  static const Duration bottomSheet = Duration(milliseconds: 300);

  // Navigation
  static const Duration navigation = Duration(milliseconds: 280);

  // Stagger
  static const Duration cardStagger = Duration(milliseconds: 40);

  // Scale
  static const double pressScale = 0.98;
  static const double strongPressScale = 0.97;

  // Curves
  static const Curve standard = Cubic(0.2, 0, 0, 1);
  static const Curve entrance = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve sheet = Curves.easeOutCubic;

  static bool reduceMotion(BuildContext context) {
    return MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  }

  static Duration duration(BuildContext context, Duration preferred) {
    return reduceMotion(context) ? Duration.zero : preferred;
  }

  static Curve curve(BuildContext context, Curve preferred) {
    return reduceMotion(context) ? Curves.linear : preferred;
  }

  static Duration cardDelay(BuildContext context, int index) {
    if (reduceMotion(context) || index <= 0) {
      return Duration.zero;
    }

    return Duration(milliseconds: cardStagger.inMilliseconds * index);
  }
}
