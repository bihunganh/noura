import 'package:flutter/material.dart';

abstract final class AppSpacing {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 40.0;
  static const xxxl = 48.0;
}

abstract final class AppRadii {
  static const small = 8.0;
  static const control = 12.0;
  static const card = 16.0;
  static const sheet = 24.0;
  static const pill = 999.0;
}

abstract final class AppSizes {
  static const compactControlHeight = 40.0;
  static const controlHeight = 48.0;
  static const touchTarget = 48.0;
  static const navigationHeight = 76.0;
  static const mobileMaxWidth = 480.0;

  static const iconSmall = 16.0;
  static const iconMedium = 20.0;
  static const iconStandard = 24.0;
  static const iconLarge = 32.0;
}

abstract final class AppDurations {
  static const quick = Duration(milliseconds: 120);
  static const standard = Duration(milliseconds: 200);
  static const emphasized = Duration(milliseconds: 320);
}

abstract final class AppShadows {
  static const appFrame = [
    BoxShadow(color: Color(0x99000000), blurRadius: 40, spreadRadius: 4),
  ];

  static const raisedControl = [
    BoxShadow(color: Color(0x520A84FF), blurRadius: 16, offset: Offset(0, 6)),
  ];
}
