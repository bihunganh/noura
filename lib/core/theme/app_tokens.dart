import 'package:flutter/material.dart';

abstract final class AppSpacing {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const ml = 20.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 40.0;
  static const xxxl = 48.0;
}

abstract final class AppRadii {
  static const small = 8.0;
  static const control = 13.0;
  static const card = 16.0;
  static const dialog = 20.0;
  static const sheet = 24.0;
  static const pill = 999.0;
}

abstract final class AppSizes {
  static const compactControlHeight = 40.0;
  static const controlHeight = 52.0;
  static const touchTarget = 48.0;
  static const navigationHeight = 72.0;
  static const mobileMaxWidth = 480.0;
  static const readableContentWidth = 420.0;

  static const iconSmall = 16.0;
  static const iconMedium = 20.0;
  static const iconStandard = 24.0;
  static const iconLarge = 32.0;
  static const iconHero = 48.0;
}

abstract final class AppDurations {
  static const micro = Duration(milliseconds: 160);
  static const selection = Duration(milliseconds: 200);
  static const screen = Duration(milliseconds: 280);
  static const illustration = Duration(milliseconds: 360);

  // Compatibility names used by existing components.
  static const quick = micro;
  static const standard = selection;
  static const emphasized = screen;
}

abstract final class AppMotion {
  static const standardCurve = Curves.easeOutCubic;
  static const emphasizedCurve = Curves.easeInOutCubic;
}

abstract final class AppShadows {
  static const appFrame = [
    BoxShadow(color: Color(0x1A102A43), blurRadius: 32, spreadRadius: 2),
  ];

  static const surface = [
    BoxShadow(color: Color(0x0F102A43), blurRadius: 16, offset: Offset(0, 6)),
  ];

  static const raisedControl = [
    BoxShadow(color: Color(0x29082B4C), blurRadius: 14, offset: Offset(0, 5)),
  ];
}
