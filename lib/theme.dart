import 'package:flutter/material.dart';

abstract final class R3Colors {
  // App chrome (white theme)
  static const background = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF4F5F7);
  static const surfacePressed = Color(0xFFE3E7EC);
  static const border = Color(0xFFE1E4E9);
  static const text = Color(0xFF111111);
  static const textDim = Color(0xFF8A919C);
  static const shadow = Color(0x1A1B1F24);
  static const accent = Color(0xFF111111);
  static const accentSoft = Color(0xFFECECEC);
  static const alert = Color(0xFFE5484D);
  static const alertDark = Color(0xFFB4232A);

  // Digital screen: black ink on white, red only for alarms
  static const lcdBg = Color(0xFFFFFFFF);
  static const lcd = Color(0xFF111111);
  static const lcdDim = Color(0x1F111111);
  static const lcdAlert = Color(0xFFD6232B);
}

ThemeData buildR3Theme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: R3Colors.background,
      colorScheme: const ColorScheme.light(
        primary: R3Colors.accent,
        surface: Colors.white,
        error: R3Colors.alert,
      ),
    );
