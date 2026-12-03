import 'package:flutter/material.dart';

abstract final class R3Colors {
  static const background = Color(0xFF000000);
  static const buttonTop = Color(0xFF3C3C3C);
  static const buttonBottom = Color(0xFF262626);
  static const buttonPressedTop = Color(0xFF5E5E5E);
  static const buttonPressedBottom = Color(0xFF444444);
  static const buttonBorder = Color(0xFF4E4E4E);
  static const text = Color(0xFFF2F2F2);
  static const textDim = Color(0xFF8C8C8C);
  static const panelOuter = Color(0xFF1D1D1D);
  static const panelInner = Color(0xFF0A0A0A);
  static const panelLine = Color(0xFF3A3A3A);
  static const warn = Color(0xFFFFB020);
  static const alert = Color(0xFFFF3B30);
  static const alertTint = Color(0x33FF3B30);
  static const warnTint = Color(0x26FFB020);
}

abstract final class R3Fonts {
  static const mono = 'monospace';
  static const monoFallback = ['RobotoMono', 'Menlo', 'Courier New', 'Courier'];
}

ThemeData buildR3Theme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: R3Colors.background,
      colorScheme: const ColorScheme.dark(
        primary: R3Colors.text,
        surface: Color(0xFF161616),
        error: R3Colors.alert,
      ),
    );
